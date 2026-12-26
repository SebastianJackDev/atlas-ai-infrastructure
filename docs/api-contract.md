# API contract

`/health/live` and `/health/ready` are public. `/metrics` requires `Authorization: Bearer <METRICS_TOKEN>`. In development, task endpoints require `x-api-key` and resolve tenant identity from `ATLAS_TENANT_KEYS`. Production authentication code accepts only `Authorization: Bearer <OIDC access token>` with a valid RS256 signature, configured issuer/audience, valid expiry, a trusted `tenant_id` claim, and the required `tasks:read` or `tasks:write` permission. The API deliberately refuses production startup until the database tenant-isolation threat boundary is fixed. Caller-supplied `x-tenant-id` is never trusted.

## POST /v1/tasks
Request:
```json
{"kind":"echo","input":{"message":"hello"},"maxAttempts":3}
```
Returns `202` and a task resource. Validation errors return `400`; missing/invalid credentials return `401`; unexpected server failures return `500`.

## GET /v1/tasks/{id}
Returns the task only within the authenticated tenant. Invalid UUIDs return `400`. A missing task or a task belonging to another tenant returns `404` to avoid disclosing cross-tenant existence.

## Health and metrics
- `GET /health/live`: process is alive.
- `GET /health/ready`: API can query PostgreSQL.
- `GET /metrics`: Prometheus exposition format; requires a separate metrics bearer token.
