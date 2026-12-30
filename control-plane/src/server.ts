import Fastify, { type FastifyInstance } from "fastify";
import helmet from "@fastify/helmet";
import rateLimit from "@fastify/rate-limit";
import { Counter, Registry, collectDefaultMetrics } from "prom-client";
import { createHash, timingSafeEqual } from "node:crypto";
import { readFileSync } from "node:fs";
import { z } from "zod";
import { databaseTenantId, pool } from "./db.js";
import { authenticateOidc, oidcConfigured } from "./auth.js";

const production = process.env.NODE_ENV === "production";
const tenantKeysSchema = z.record(z.string().regex(/^[a-zA-Z0-9_-]{1,64}$/), z.string().min(32));
const tenantKeys: Record<string, string> = tenantKeysSchema.parse(JSON.parse(process.env.ATLAS_TENANT_KEYS ?? "{}"));
if (production && !oidcConfigured()) throw new Error("Production startup blocked: configure OIDC_ISSUER, OIDC_AUDIENCE and OIDC_JWKS_URL");
if (production && !databaseTenantId) throw new Error("Production startup blocked: a dedicated per-tenant PostgreSQL principal is required.");
if (!production && Object.keys(tenantKeys).length === 0) throw new Error("ATLAS_TENANT_KEYS must map tenant IDs to unique API keys of at least 32 characters in development");
if (new Set(Object.values(tenantKeys)).size !== Object.values(tenantKeys).length) throw new Error("Each tenant must have a unique API key");
const metricsTokenCurrent = process.env.METRICS_TOKEN_FILE
  ? readFileSync(process.env.METRICS_TOKEN_FILE, "utf8").trim()
  : process.env.METRICS_TOKEN;
const metricsTokenPrevious = process.env.METRICS_TOKEN_PREVIOUS_FILE
  ? readFileSync(process.env.METRICS_TOKEN_PREVIOUS_FILE, "utf8").trim()
  : process.env.METRICS_TOKEN_PREVIOUS;
const metricsTokens = [metricsTokenCurrent, ...(metricsTokenPrevious ?? "").split(",")].filter((v): v is string => Boolean(v));
if (metricsTokens.length === 0 || metricsTokens.some((token) => token.length < 32)) throw new Error("METRICS_TOKEN and any previous token must be at least 32 characters");
const maxActiveTasksPerTenant = z.coerce.number().int().min(1).max(100000).default(1000).parse(process.env.MAX_ACTIVE_TASKS_PER_TENANT);

const registry = new Registry();
collectDefaultMetrics({ register: registry });
const admitted = new Counter({ name: "atlas_tasks_admitted_total", help: "Tasks admitted", registers: [registry] });
const authFailures = new Counter({ name: "atlas_auth_failures_total", help: "Authentication failures", registers: [registry] });
const createSchema = z.object({
  kind: z.literal("echo"),
  input: z.record(z.string(), z.unknown()).default({}),
  maxAttempts: z.number().int().min(1).max(20).default(3),
}).strict();
const uuidSchema = z.string().uuid();
const idempotencyKeySchema = z.string().regex(/^[A-Za-z0-9._:-]{8,128}$/);

function stableJson(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(stableJson).join(",")}]`;
  if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return `{${Object.keys(record).sort().map((key) => `${JSON.stringify(key)}:${stableJson(record[key])}`).join(",")}}`;
  }
  return JSON.stringify(value) ?? "null";
}

type TenantRequest = { tenantId?: string; subject?: string };
function equalSecret(a: string, b: string): boolean {
  const left = createHash("sha256").update(a).digest();
  const right = createHash("sha256").update(b).digest();
  return timingSafeEqual(left, right);
}

export async function buildApp(): Promise<FastifyInstance> {
  const app = Fastify({
    logger: true,
    bodyLimit: 256 * 1024,
    requestIdHeader: "x-request-id",
    requestIdLogLabel: "request_id",
  });
  await app.register(helmet);
  await app.register(rateLimit, { max: 120, timeWindow: "1 minute", keyGenerator: (req) => req.ip });

  app.addHook("preHandler", async (req, reply) => {
    const pathname = req.url.split("?", 1)[0];
    if (pathname === "/health/live" || pathname === "/health/ready") return;
    if (pathname === "/metrics") {
      const supplied = req.headers.authorization?.startsWith("Bearer ") ? req.headers.authorization.slice(7) : "";
      if (!metricsTokens.some((token) => equalSecret(supplied, token))) return reply.code(401).send({ error: "unauthorized" });
      return;
    }
    const requiredPermission = req.method === "POST" ? "tasks:write" : "tasks:read";
    const authorization = req.headers.authorization;
    if (production) {
      const bearer = typeof authorization === "string" && authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
      const identity = bearer ? await authenticateOidc(bearer, requiredPermission) : null;
      if (!identity) { authFailures.inc(); return reply.code(401).send({ error: "unauthorized" }); }
      if (identity.tenantId !== databaseTenantId) {
        authFailures.inc();
        return reply.code(403).send({ error: "tenant_database_identity_mismatch" });
      }
      (req as typeof req & TenantRequest).tenantId = identity.tenantId;
      (req as typeof req & TenantRequest).subject = identity.subject;
    } else {
      const supplied = req.headers["x-api-key"];
      if (typeof supplied !== "string") { authFailures.inc(); return reply.code(401).send({ error: "unauthorized" }); }
      let tenantId: string | undefined;
      for (const [candidateTenant, key] of Object.entries(tenantKeys)) if (equalSecret(supplied, key)) tenantId = candidateTenant;
      if (!tenantId) { authFailures.inc(); return reply.code(401).send({ error: "unauthorized" }); }
      (req as typeof req & TenantRequest).tenantId = tenantId;
    }
  });

  app.get("/health/live", async () => ({ status: "live" }));
  app.get("/health/ready", async (_req, reply) => {
    try { await pool.query("SELECT 1"); return { status: "ready" }; }
    catch { return reply.code(503).send({ status: "not_ready" }); }
  });
  app.get("/metrics", async (_req, reply) => {
    reply.header("content-type", registry.contentType);
    return registry.metrics();
  });

  app.post("/v1/tasks", async (req, reply) => {
    const parsed = createSchema.safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: "invalid_request", details: parsed.error.flatten() });
    const tenantId = (req as typeof req & TenantRequest).tenantId!;
    const rawIdempotencyKey = req.headers["idempotency-key"];
    if (rawIdempotencyKey !== undefined && (typeof rawIdempotencyKey !== "string" || !idempotencyKeySchema.safeParse(rawIdempotencyKey).success)) {
      return reply.code(400).send({ error: "invalid_idempotency_key" });
    }
    const idempotencyKey = typeof rawIdempotencyKey === "string" ? rawIdempotencyKey : undefined;
    const requestHash = createHash("sha256").update(stableJson(parsed.data)).digest("hex");
    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      await client.query("SELECT set_config('app.tenant_id', $1, true)", [tenantId]);
      if (idempotencyKey) {
        const reserved = await client.query(
          `INSERT INTO idempotency_keys(tenant_id,key,request_hash,expires_at)
           VALUES($1,$2,$3,now()+interval '24 hours')
           ON CONFLICT (tenant_id,key) DO UPDATE
             SET request_hash=EXCLUDED.request_hash,task_id=NULL,created_at=now(),expires_at=EXCLUDED.expires_at
             WHERE idempotency_keys.expires_at <= now()
           RETURNING key`, [tenantId, idempotencyKey, requestHash],
        );
        if (reserved.rowCount === 0) {
          const existing = await client.query(
            `SELECT request_hash,task_id FROM idempotency_keys WHERE tenant_id=$1 AND key=$2`,
            [tenantId, idempotencyKey],
          );
          const existingRecord = existing.rows[0];
          if (!existingRecord || existingRecord.request_hash.trim() !== requestHash) {
            await client.query("ROLLBACK");
            return reply.code(409).send({ error: "idempotency_key_conflict" });
          }
          if (existingRecord.task_id) {
            const priorTask = await client.query(
              `SELECT id,tenant_id,kind,status,attempts,max_attempts,created_at FROM tasks WHERE id=$1 AND tenant_id=$2`,
              [existingRecord.task_id, tenantId],
            );
            if (priorTask.rowCount) {
              await client.query("COMMIT");
              reply.header("Idempotency-Replayed", "true");
              return reply.code(202).send(priorTask.rows[0]);
            }
          }
          await client.query("ROLLBACK");
          return reply.code(409).send({ error: "idempotency_record_incomplete" });
        }
      }
      // Serialize admission per tenant so concurrent requests cannot bypass the active-task quota.
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [tenantId]);
      const active = await client.query(
        `SELECT count(*)::int AS active_count FROM tasks WHERE tenant_id=$1 AND status IN ('queued','running')`,
        [tenantId],
      );
      if (active.rows[0].active_count >= maxActiveTasksPerTenant) {
        await client.query("ROLLBACK");
        return reply.code(429).send({ error: "tenant_active_task_quota_exceeded", limit: maxActiveTasksPerTenant });
      }
      const inserted = await client.query(
        `INSERT INTO tasks(tenant_id,kind,input,status,max_attempts)
         VALUES($1,$2,$3,'queued',$4)
         RETURNING id,tenant_id,kind,status,attempts,max_attempts,created_at`,
        [tenantId, parsed.data.kind, JSON.stringify(parsed.data.input), parsed.data.maxAttempts],
      );
      const task = inserted.rows[0];
      if (idempotencyKey) {
        await client.query(`UPDATE idempotency_keys SET task_id=$3 WHERE tenant_id=$1 AND key=$2`, [tenantId, idempotencyKey, task.id]);
      }
      await client.query(
        `INSERT INTO audit_events(tenant_id,aggregate_id,event_type,actor,payload)
         VALUES($1,$2,'task.created',$4,$3)`,
        [tenantId, task.id, JSON.stringify({ kind: task.kind }), (req as typeof req & TenantRequest).subject ?? "api-key"],
      );
      await client.query("COMMIT");
      admitted.inc();
      return reply.code(202).send(task);
    } catch (err) {
      try { await client.query("ROLLBACK"); } catch (rollbackErr) { req.log.error({ err: rollbackErr }, "rollback failed"); }
      req.log.error({ err }, "task admission failed");
      return reply.code(500).send({ error: "internal_error", requestId: req.id });
    } finally { client.release(); }
  });

  app.get<{ Params: { id: string } }>("/v1/tasks/:id", async (req, reply) => {
    const parsedId = uuidSchema.safeParse(req.params.id);
    if (!parsedId.success) return reply.code(400).send({ error: "invalid_task_id" });
    const tenantId = (req as typeof req & TenantRequest).tenantId!;
    const client = await pool.connect();
    try {
      await client.query("BEGIN READ ONLY");
      await client.query("SELECT set_config('app.tenant_id', $1, true)", [tenantId]);
      const result = await client.query(
        `SELECT id,kind,status,attempts,max_attempts,output,last_error,created_at,updated_at
         FROM tasks WHERE id=$1 AND tenant_id=$2`, [parsedId.data, tenantId],
      );
      await client.query("COMMIT");
      if (!result.rowCount) return reply.code(404).send({ error: "not_found" });
      return result.rows[0];
    } catch (err) {
      try { await client.query("ROLLBACK"); } catch (rollbackErr) { req.log.error({ err: rollbackErr }, "rollback failed"); }
      req.log.error({ err }, "task lookup failed");
      return reply.code(500).send({ error: "internal_error", requestId: req.id });
    } finally { client.release(); }
  });

  app.setErrorHandler((error, req, reply) => {
    const statusCode = error instanceof Error && "statusCode" in error && typeof error.statusCode === "number" ? error.statusCode : 500;
    if (statusCode >= 500) req.log.error({ err: error }, "unhandled request error");
    if (statusCode === 413) return reply.code(413).send({ error: "payload_too_large", requestId: req.id });
    if (statusCode === 429) return reply.code(429).send({ error: "rate_limit_exceeded", requestId: req.id });
    if (statusCode >= 400 && statusCode < 500) {
      return reply.code(statusCode).send({ error: "bad_request", requestId: req.id });
    }
    return reply.code(500).send({ error: "internal_error", requestId: req.id });
  });
  return app;
}

if (process.env.NODE_ENV !== "test") {
  const app = await buildApp();
  const port = Number(process.env.PORT ?? 8080);
  await app.listen({ host: "0.0.0.0", port });
  const shutdown = async (signal: string) => {
    app.log.info({ signal }, "shutdown_started");
    try { await app.close(); await pool.end(); process.exit(0); }
    catch (err) { app.log.error({ err }, "shutdown_failed"); process.exit(1); }
  };
  process.once("SIGTERM", () => void shutdown("SIGTERM"));
  process.once("SIGINT", () => void shutdown("SIGINT"));
}
