# Architecture and invariants

## Request path
1. In development, clients authenticate with a tenant-specific API key. Production authentication code validates RS256 OIDC access tokens against JWKS, checks issuer/audience/time claims, and requires a trusted tenant claim plus explicit task permissions. Production deployments use separate per-tenant API and worker PostgreSQL logins, with RLS derived from `session_user`; this design remains unverified until the PostgreSQL compromise tests pass. Caller-supplied tenant headers are ignored.
2. API validates the payload and starts a PostgreSQL transaction.
3. Task row and `task.created` audit event commit atomically.
4. API returns `202 Accepted` with the task identifier.
5. A worker claims one eligible task under a row lock, increments attempts and lease generation, and commits ownership.
6. Worker executes the registered handler and acknowledges only if both worker ID and lease generation still match.
7. Client polls the tenant-scoped task endpoint for terminal state. Worker state transitions and their audit events commit atomically.

## Invariants
- A task is never visible across tenants through the public task-read endpoint.
- Task admission and its audit record are atomic.
- A stale worker cannot acknowledge a task after a newer lease generation has been issued.
- A task can execute more than once after a crash; handlers must be idempotent.
- The database is authoritative; worker memory is disposable.

## Deliberate limits
This release is a single-region reference implementation. The echo handler has no model-provider integration. OIDC JWT validation and per-tenant PostgreSQL principal isolation are implemented as a candidate, but identity-provider lifecycle configuration, database compromise-test execution, distributed tracing, production SLOs, and measured scale evidence remain incomplete.


## Admission idempotency and worker audit

The API can reserve an idempotency key within the authenticated tenant and create the task, idempotency record, and `task.created` audit event in one transaction. A same-body retry within 24 hours replays the original task; a different-body retry conflicts. The worker writes `task.started` with the lease generation in the claim transaction, and writes terminal/retry audit events in the same transaction as the task state change. External side effects are not exactly-once; use an outbox and idempotent downstream consumers before adding such handlers.
