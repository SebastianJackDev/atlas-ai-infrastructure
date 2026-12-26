import { beforeAll, afterAll, describe, expect, it } from "vitest";

process.env.NODE_ENV = "test";
process.env.ATLAS_TENANT_KEYS = JSON.stringify({ tenant_a: "tenant-a-key-0123456789abcdef0123456789abcdef", tenant_b: "tenant-b-key-0123456789abcdef0123456789abcdef" });
process.env.METRICS_TOKEN = "metrics-token-0123456789abcdef0123456789abcdef";
process.env.MAX_ACTIVE_TASKS_PER_TENANT = "2";
process.env.DATABASE_URL ??= "postgres://unused:unused@127.0.0.1:1/unused";

const [{ buildApp }, { pool }] = await Promise.all([import("./server.js"), import("./db.js")]);
const app = await buildApp();

afterAll(async () => { await app.close(); await pool.end(); });

describe("HTTP security boundary", () => {
  it("keeps liveness public", async () => {
    const response = await app.inject({ method: "GET", url: "/health/live" });
    expect(response.statusCode).toBe(200);
  });
  it("rejects missing API credentials", async () => {
    const response = await app.inject({ method: "POST", url: "/v1/tasks", payload: { kind: "echo" } });
    expect(response.statusCode).toBe(401);
  });
  it("preserves client error status for malformed JSON", async () => {
    const response = await app.inject({
      method: "POST", url: "/v1/tasks",
      headers: { "content-type": "application/json", "x-api-key": "tenant-a-key-0123456789abcdef0123456789abcdef" },
      payload: "{invalid-json",
    });
    expect(response.statusCode).toBe(400);
    expect(response.json().error).toBe("bad_request");
  });
  it("does not trust a caller-supplied tenant header", async () => {
    const response = await app.inject({
      method: "GET", url: "/v1/tasks/not-a-uuid",
      headers: { "x-api-key": "tenant-a-key-0123456789abcdef0123456789abcdef", "x-tenant-id": "tenant_victim" },
    });
    expect(response.statusCode).toBe(400);
    expect(response.json()).toEqual({ error: "invalid_task_id" });
  });
  it("rejects malformed idempotency keys before database access", async () => {
    const response = await app.inject({
      method: "POST", url: "/v1/tasks",
      headers: { "x-api-key": "tenant-a-key-0123456789abcdef0123456789abcdef", "idempotency-key": "bad key" },
      payload: { kind: "echo" },
    });
    expect(response.statusCode).toBe(400);
    expect(response.json().error).toBe("invalid_idempotency_key");
  });
  it("protects metrics with a separate bearer token", async () => {
    const denied = await app.inject({ method: "GET", url: "/metrics" });
    const allowed = await app.inject({ method: "GET", url: "/metrics", headers: { authorization: "Bearer metrics-token-0123456789abcdef0123456789abcdef" } });
    const queryStringBypass = await app.inject({ method: "GET", url: "/metrics?format=prometheus", headers: { "x-api-key": "tenant-a-key-0123456789abcdef0123456789abcdef" } });
    expect(denied.statusCode).toBe(401);
    expect(queryStringBypass.statusCode).toBe(401);
    expect(allowed.statusCode).toBe(200);
  });
  it("rejects unknown API keys even when a tenant header is supplied", async () => {
    const response = await app.inject({ method: "GET", url: "/v1/tasks/not-a-uuid", headers: { "x-api-key": "wrong-key", "x-tenant-id": "tenant_a" } });
    expect(response.statusCode).toBe(401);
  });
});

const integrationEnabled = process.env.ATLAS_INTEGRATION_TESTS === "1";
describe("PostgreSQL tenant isolation integration", () => {
  it.skipIf(!integrationEnabled)("creates tasks and prevents cross-tenant reads regardless of x-tenant-id", async () => {
    const created = await app.inject({
      method: "POST", url: "/v1/tasks",
      headers: { "x-api-key": "tenant-a-key-0123456789abcdef0123456789abcdef", "x-tenant-id": "tenant_b" },
      payload: { kind: "echo", input: { integration: true } },
    });
    expect(created.statusCode).toBe(202);
    const taskId = created.json().id as string;
    const ownerRead = await app.inject({ method: "GET", url: `/v1/tasks/${taskId}`, headers: { "x-api-key": "tenant-a-key-0123456789abcdef0123456789abcdef" } });
    const otherTenantRead = await app.inject({ method: "GET", url: `/v1/tasks/${taskId}`, headers: { "x-api-key": "tenant-b-key-0123456789abcdef0123456789abcdef" } });
    expect(ownerRead.statusCode).toBe(200);
    expect(otherTenantRead.statusCode).toBe(404);
  });
  it.skipIf(!integrationEnabled)("replays idempotent admissions and rejects key reuse with a different body", async () => {
    const headers = { "x-api-key": "tenant-a-key-0123456789abcdef0123456789abcdef", "idempotency-key": "request-12345678" };
    const first = await app.inject({ method: "POST", url: "/v1/tasks", headers, payload: { kind: "echo", input: { stable: true } } });
    const replay = await app.inject({ method: "POST", url: "/v1/tasks", headers, payload: { input: { stable: true }, kind: "echo" } });
    const conflict = await app.inject({ method: "POST", url: "/v1/tasks", headers, payload: { kind: "echo", input: { stable: false } } });
    expect(first.statusCode).toBe(202);
    expect(replay.statusCode).toBe(202);
    expect(replay.headers["idempotency-replayed"]).toBe("true");
    expect(replay.json().id).toBe(first.json().id);
    expect(conflict.statusCode).toBe(409);
  });

  it.skipIf(!integrationEnabled)("serializes concurrent admission at the tenant active-task quota", async () => {
    const headers = { "x-api-key": "tenant-b-key-0123456789abcdef0123456789abcdef" };
    const send = () => app.inject({ method: "POST", url: "/v1/tasks", headers, payload: { kind: "echo", input: { quota: true } } });
    const responses = await Promise.all([send(), send(), send()]);
    expect(responses.map((response) => response.statusCode).sort()).toEqual([202, 202, 429]);
    const rejected = responses.find((response) => response.statusCode === 429);
    expect(rejected?.json().error).toBe("tenant_active_task_quota_exceeded");
  });

});
