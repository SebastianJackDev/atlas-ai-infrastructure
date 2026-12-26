package main

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type Task struct {
	ID          string
	TenantID    string
	Kind        string
	Input       map[string]any
	Generation  int64
	Attempts    int
	MaxAttempts int
}

func main() {
	dsn := os.Getenv("DATABASE_URL")
	if file := os.Getenv("DATABASE_URL_FILE"); file != "" {
		secret, readErr := os.ReadFile(file)
		if readErr != nil {
			slog.Error("DATABASE_URL_FILE could not be read", "error", readErr)
			os.Exit(1)
		}
		dsn = strings.TrimSpace(string(secret))
	}
	if dsn == "" {
		slog.Error("DATABASE_URL or DATABASE_URL_FILE is required")
		os.Exit(1)
	}
	workerID := os.Getenv("WORKER_ID")
	if workerID == "" {
		workerID = "atlas-worker"
	}
	concurrency, err := parseWorkerConcurrency(os.Getenv("WORKER_CONCURRENCY"))
	if err != nil {
		slog.Error("invalid worker concurrency", "error", err)
		os.Exit(1)
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	config, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		slog.Error("database configuration invalid", "error", err)
		os.Exit(1)
	}
	if os.Getenv("APP_ENV") == "production" {
		dbURL, parseErr := url.Parse(dsn)
		tenantID := os.Getenv("WORKER_TENANT_ID")
		if parseErr != nil || dbURL == nil {
			slog.Error("production worker database URL is invalid")
			os.Exit(1)
		}
		query := dbURL.Query()
		if (dbURL.Scheme != "postgres" && dbURL.Scheme != "postgresql") || !validTenantID(tenantID) || dbURL.User == nil || dbURL.User.Username() != "atlas_worker_"+tenantID || query.Get("sslmode") != "verify-full" || query.Get("sslrootcert") == "" || config.ConnConfig.TLSConfig == nil || config.ConnConfig.TLSConfig.InsecureSkipVerify {
			slog.Error("production worker requires a fixed tenant ID, matching atlas_worker_<tenant> database login, and verified PostgreSQL TLS")
			os.Exit(1)
		}
	}
	config.MaxConns = int32(concurrency + 2)
	config.MinConns = 1
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		slog.Error("database connection failed", "error", err)
		os.Exit(1)
	}
	defer pool.Close()
	slog.Info("worker_started", "worker_id", workerID, "concurrency", concurrency)
	semaphore := make(chan struct{}, concurrency)
	var workers sync.WaitGroup
	for ctx.Err() == nil {
		if len(semaphore) >= cap(semaphore) {
			if !sleep(ctx, 100*time.Millisecond) {
				break
			}
			continue
		}
		task, err := claim(ctx, pool, workerID)
		if err != nil {
			slog.Error("claim_failed", "error", err)
			if !sleep(ctx, time.Second) {
				break
			}
			continue
		}
		if task == nil {
			if !sleep(ctx, 500*time.Millisecond) {
				break
			}
			continue
		}
		semaphore <- struct{}{}
		workers.Add(1)
		go func(t Task) {
			defer workers.Done()
			defer func() { <-semaphore }()
			runTask(ctx, pool, t, workerID)
		}(*task)
	}
	stop()
	workers.Wait()
}

func validTenantID(value string) bool {
	if len(value) < 1 || len(value) > 50 {
		return false
	}
	for _, r := range value {
		if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || r == '_' || r == '-') {
			return false
		}
	}
	return true
}

func parseWorkerConcurrency(raw string) (int, error) {
	if raw == "" {
		return 4, nil
	}
	parsed, err := strconv.Atoi(raw)
	if err != nil || parsed < 1 || parsed > 64 {
		return 0, errors.New("WORKER_CONCURRENCY must be an integer between 1 and 64")
	}
	return parsed, nil
}

func claim(ctx context.Context, pool *pgxpool.Pool, worker string) (*Task, error) {
	tx, err := pool.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)
	// Expired final-attempt leases cannot be retried; mark them terminal before claiming.
	if _, err := tx.Exec(ctx, `
    WITH expired AS (
      UPDATE tasks SET status='failed', lease_owner=NULL, lease_expires_at=NULL,
        last_error=COALESCE(last_error,'worker lease expired after final attempt'), updated_at=now()
      WHERE status='running' AND lease_expires_at<now() AND attempts>=max_attempts
      RETURNING id,tenant_id,last_error
    )
    INSERT INTO audit_events(tenant_id,aggregate_id,event_type,actor,payload)
    SELECT tenant_id,id,'task.failed', $1, jsonb_build_object('reason',last_error) FROM expired`, worker); err != nil {
		return nil, err
	}
	var t Task
	var raw []byte
	err = tx.QueryRow(ctx, `
    SELECT id::text,tenant_id,kind,input,attempts,max_attempts
    FROM tasks
    WHERE attempts < max_attempts
      AND ((status='queued' AND available_at<=now())
       OR (status='running' AND lease_expires_at<now()))
    ORDER BY available_at,created_at
    LIMIT 1
    FOR UPDATE SKIP LOCKED`).Scan(&t.ID, &t.TenantID, &t.Kind, &raw, &t.Attempts, &t.MaxAttempts)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, tx.Commit(ctx)
		}
		return nil, err
	}
	if err := json.Unmarshal(raw, &t.Input); err != nil {
		return nil, err
	}
	err = tx.QueryRow(ctx, `
    UPDATE tasks SET status='running',attempts=attempts+1,lease_owner=$2,
      lease_expires_at=now()+interval '30 seconds',lease_generation=lease_generation+1,updated_at=now()
    WHERE id=$1 RETURNING lease_generation,tenant_id`, t.ID, worker).Scan(&t.Generation, &t.TenantID)
	if err != nil {
		return nil, err
	}
	t.Attempts++
	startedPayload, _ := json.Marshal(map[string]any{"attempt": t.Attempts, "leaseGeneration": t.Generation})
	if _, err := tx.Exec(ctx, `INSERT INTO audit_events(tenant_id,aggregate_id,event_type,actor,payload)
		VALUES($1,$2,'task.started',$3,$4)`, t.TenantID, t.ID, worker, startedPayload); err != nil {
		return nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	return &t, nil
}

func runTask(parent context.Context, p *pgxpool.Pool, t Task, worker string) {
	ctx, cancel := context.WithCancel(parent)
	defer cancel()
	heartbeatDone := make(chan struct{})
	go func() {
		defer close(heartbeatDone)
		ticker := time.NewTicker(10 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				tag, err := p.Exec(ctx, `UPDATE tasks SET lease_expires_at=now()+interval '30 seconds',updated_at=now()
					WHERE id=$1 AND lease_owner=$2 AND lease_generation=$3 AND status='running'`, t.ID, worker, t.Generation)
				if err != nil || tag.RowsAffected() != 1 {
					slog.Error("lease_heartbeat_failed", "task_id", t.ID, "error", err)
					cancel()
					return
				}
			}
		}
	}()
	output, runErr := execute(ctx, t)
	cancel()
	<-heartbeatDone
	if parent.Err() != nil {
		return
	}
	if runErr != nil {
		if err := fail(parent, p, t, worker, runErr.Error()); err != nil {
			slog.Error("task_failure_update_failed", "task_id", t.ID, "error", err)
		}
	} else if err := complete(parent, p, t, worker, output); err != nil {
		slog.Error("task_completion_update_failed", "task_id", t.ID, "error", err)
	}
}

func sleep(ctx context.Context, d time.Duration) bool {
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-t.C:
		return true
	}
}

func execute(ctx context.Context, t Task) (map[string]any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	switch t.Kind {
	case "echo":
		return map[string]any{"echo": t.Input, "taskId": t.ID}, nil
	default:
		return nil, &unsupportedKind{kind: t.Kind}
	}
}

type unsupportedKind struct{ kind string }

func (e *unsupportedKind) Error() string { return "unsupported task kind: " + e.kind }

func complete(ctx context.Context, p *pgxpool.Pool, t Task, worker string, out map[string]any) error {
	raw, err := json.Marshal(out)
	if err != nil {
		return err
	}
	tx, err := p.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	var tenantID string
	err = tx.QueryRow(ctx, `UPDATE tasks SET status='succeeded',output=$4,lease_owner=NULL,lease_expires_at=NULL,updated_at=now()
    WHERE id=$1 AND lease_owner=$2 AND lease_generation=$3 AND status='running' RETURNING tenant_id`,
		t.ID, worker, t.Generation, raw).Scan(&tenantID)
	if errors.Is(err, pgx.ErrNoRows) {
		return context.Canceled // A newer lease fenced this worker out.
	}
	if err != nil {
		return err
	}
	successPayload, _ := json.Marshal(map[string]any{"attempt": t.Attempts})
	if _, err := tx.Exec(ctx, `INSERT INTO audit_events(tenant_id,aggregate_id,event_type,actor,payload)
		VALUES($1,$2,'task.succeeded',$3,$4)`, tenantID, t.ID, worker, successPayload); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

func fail(ctx context.Context, p *pgxpool.Pool, t Task, worker, message string) error {
	if runes := []rune(message); len(runes) > 2048 {
		message = string(runes[:2048])
	}
	delay := time.Duration(1<<min(t.Attempts, 8)) * time.Second
	tx, err := p.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	var tenantID, status string
	err = tx.QueryRow(ctx, `UPDATE tasks SET status=CASE WHEN attempts>=max_attempts THEN 'failed' ELSE 'queued' END,
    available_at=now()+$4::interval,last_error=$5,lease_owner=NULL,lease_expires_at=NULL,updated_at=now()
    WHERE id=$1 AND lease_owner=$2 AND lease_generation=$3 AND status='running' RETURNING tenant_id,status`,
		t.ID, worker, t.Generation, delay.String(), message).Scan(&tenantID, &status)
	if errors.Is(err, pgx.ErrNoRows) {
		return context.Canceled // A newer lease fenced this worker out.
	}
	if err != nil {
		return err
	}
	eventType := "task.retry_scheduled"
	if status == "failed" {
		eventType = "task.failed"
	}
	payload, _ := json.Marshal(map[string]any{"attempt": t.Attempts, "status": status, "error": message})
	if _, err := tx.Exec(ctx, `INSERT INTO audit_events(tenant_id,aggregate_id,event_type,actor,payload)
		VALUES($1,$2,$3,$4,$5)`, tenantID, t.ID, eventType, worker, payload); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
