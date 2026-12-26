# Atlas AI Infrastructure

**Release:** v0.4.15 (five-stage release-gate hardening candidate)

A reference platform for durable, multi-tenant execution of AI-agent workloads. It demonstrates control-plane design, durable task admission, lease-based worker coordination, retries, tenant isolation, auditability, and operational observability.

> **Status: engineering preview.** This repository is a substantial starting point, not a production certification or proof of scale. Run the checks and complete the production gates before handling customer workloads.


> **Release decision (2026-12-21): NOT APPROVED FOR PRODUCTION.** This candidate implements per-tenant PostgreSQL principals and `session_user`-bound RLS, but PostgreSQL integration, dependency-locked builds, Docker runtime, recovery drills, and independent security/scale validation have not passed. Do not use real customer data. See [PRODUCTION-RELEASE-GATE.md](PRODUCTION-RELEASE-GATE.md) and the [five-stage production execution plan](docs/five-stage-production-execution.md).

## Architecture

- **Control plane (TypeScript / Fastify):** tenant-scoped API, task admission, status reads, health endpoints, Prometheus metrics.
- **Execution worker (Go):** claims durable tasks using PostgreSQL row locking, executes a pluggable handler, claims leased tasks and acknowledges success/failure.
- **PostgreSQL:** source of truth for tasks, leases, attempts, and audit events.
- **At-least-once execution:** workers may retry after crashes. Handlers must be idempotent; exactly-once side effects are not promised.
- **Fencing:** every claim increments a monotonically increasing lease generation. A stale worker cannot complete a task after a newer claim.
- **Tenant identity:** development uses tenant-specific API keys; production OIDC/JWKS RS256 verification and permission checks are implemented, but the production startup guard remains until the database isolation boundary is safe against API-process compromise.

## Quick start (hardened candidate)

Requirements: Docker Compose v2. Copy `.env.example` to `.env` and replace every placeholder with a different randomly generated secret. Configure `ATLAS_TENANT_KEYS` as a JSON object mapping each development tenant ID to its own unique API key (at least 32 characters). The API is bound to `127.0.0.1` by default. This quick start is development/reference only; production requires OIDC and remains blocked until the tenant-isolation architecture is independently verified.

```bash
cp .env.example .env
# Edit .env and replace every placeholder before starting.
docker compose config
docker compose up --build
```

API: `http://127.0.0.1:8080`  
Readiness: `http://127.0.0.1:8080/health/ready`  
Metrics: `GET /metrics` with `Authorization: Bearer $METRICS_TOKEN`.

PostgreSQL is not published to the host. The API and worker use separate non-superuser database roles. Database initialization scripts run only when the PostgreSQL volume is first created; do not delete a production volume to apply schema or credential changes.

## API

Create a task in development (replace the example key with the tenant's configured key):

```bash
curl -X POST http://127.0.0.1:8080/v1/tasks \
  -H 'content-type: application/json' \
  -H 'x-api-key: YOUR_TENANT_API_KEY' \
  -H 'Idempotency-Key: demo-request-0001' \
  -d '{"kind":"echo","input":{"message":"hello Atlas"},"maxAttempts":3}'
```

Get a task in development:

```bash
curl http://127.0.0.1:8080/v1/tasks/TASK_ID \
  -H 'x-api-key: YOUR_TENANT_API_KEY'
```

In development, tenant identity is resolved from the API key. The production authentication contract requires an OIDC access token with `tasks:read` / `tasks:write` permission and a trusted `tenant_id` claim, but production startup is currently blocked by the database isolation gate. `x-tenant-id` is never trusted.

## Development

```bash
cd control-plane
npm install
npm run typecheck
npm test
npm run build
```

```bash
cd worker
go test ./...
go test -race ./...
```

## Delivery guarantees and design boundaries

- Task admission is transactional with its audit event.
- Claiming is safe across concurrent workers via `FOR UPDATE SKIP LOCKED`.
- Leases expire; a later worker may reclaim the task.
- A lease generation acts as a fencing token for completion.
- Retries use bounded exponential backoff.
- The platform provides at-least-once task execution. External side effects require idempotency keys or an outbox/inbox integration.
- The included `echo` handler is a deterministic demo. No LLM provider is called and no model credentials are required.

## Production readiness gates

This is a hardened engineering candidate, not a production certification or a 100/100 claim. The production candidate now requires separate per-tenant API and worker logins, with PostgreSQL RLS bound to `session_user`. The design and compromise tests still require execution on PostgreSQL 16 and independent review. Complete the release gates in [PRODUCTION-RELEASE-GATE.md](PRODUCTION-RELEASE-GATE.md) before accepting real customer workloads.

## Repository map

```text
.
├── control-plane/       # TypeScript HTTP API
├── worker/              # Go durable worker
├── db/                  # PostgreSQL schema
├── deploy/              # Prometheus scrape config
├── ops/                 # Encrypted backup and restore-drill scripts
├── docker-compose.production.yml # External-PostgreSQL deployment template
├── docs/                # ADRs, threat model, runbook
├── .github/workflows/   # CI
└── docker-compose.yml
```


## Production status

**NOT APPROVED FOR PRODUCTION.** Per-tenant API/worker database identities and `session_user`-based RLS are implemented as a candidate, but the PostgreSQL compromise tests, full integration suite, supply-chain checks, restore drills, and independent security review have not passed. Do not process real customer data before the documented release gates pass.


## Tenant quotas and worker concurrency

The API enforces a configurable active-task quota per tenant (`MAX_ACTIVE_TASKS_PER_TENANT`, default 1000). Admission uses a transaction-scoped advisory lock per tenant to prevent concurrent requests from racing past the quota. The worker runs a bounded number of tasks concurrently (`WORKER_CONCURRENCY`, default 4, range 1–64); capacity should be load-tested and tuned against database connections and task handler resource use. Apply `db/migrations/003_tenant_active_quota.sql` to existing databases before deploying this release.

## Idempotent task admission

`POST /v1/tasks` accepts an optional `Idempotency-Key` header (8–128 characters from letters, digits, `.`, `_`, `:`, and `-`). The key is scoped to the authenticated tenant and retained for 24 hours. Repeating the same key and normalized request body returns the original task with `Idempotency-Replayed: true`; reusing the key with a different body returns `409 idempotency_key_conflict`. This protects task admission only; integrations that cause external side effects still need a transactional outbox and idempotent consumers.

For an existing database, apply `db/migrations/002_idempotency.sql` as the database owner before deploying the API version that uses this feature. Fresh databases receive the table from `db/001_init.sql`.

## Production security boundary

The legacy shared PostgreSQL logins plus `app.tenant_id` custom GUC are not safe against service-process compromise and remain development/integration-only. The production candidate instead requires one API login (`atlas_tenant_<id>`) and one worker login (`atlas_worker_<id>`) per tenant; RLS derives the tenant from PostgreSQL `session_user`. The design and two-tenant SQL compromise tests are specified in [ADR 0003](docs/adr/0003-tenant-identity-boundary.md), but have not yet been executed against PostgreSQL 16.


## Production tenant deployment model (v0.4.6 candidate)

Production API and worker instances are single-tenant. Provision API and worker logins named `atlas_tenant_<tenant-id>` and `atlas_worker_<tenant-id>` using `db/provision_tenant_role.sql` and `db/provision_worker_role.sql`, apply migration `db/migrations/004_tenant_principal_rls.sql`, and deploy one API/worker pair with a single `TENANT_ID` and separate secrets for that tenant. The OIDC tenant claim must match the fixed database principal. Never use the legacy shared `atlas_api` or `atlas_worker` login for production. This candidate is not production-approved until the PostgreSQL compromise test, integration suite, dependency and security scans, backup/restore drill, and load/failover gates pass in staging.
