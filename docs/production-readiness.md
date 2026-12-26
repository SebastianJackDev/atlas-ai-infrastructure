# Production readiness gate

This repository is a hardened deployment candidate, not a certification that production is safe. Do not onboard real customer data until every gate below has passed in the target environment.

## Implemented in this candidate
- Development tenant identity is derived from a tenant-specific API key; `x-tenant-id` is not trusted. Production OIDC/JWKS RS256 validation and task permission checks are implemented. Production startup requires a fixed per-tenant DB principal and matching OIDC tenant claim.
- PostgreSQL API and worker logins are separate. The API login is non-superuser and receives tenant-scoped RLS policies; the worker has the minimum cross-tenant task access needed to execute the queue.
- Metrics require a separate bearer secret; health endpoints expose only liveness/readiness.
- API request size, rate, DB connection, statement and query timeouts are bounded.
- Production API requires OIDC, a fixed `TENANT_ID` (passed to both services), and a matching `atlas_tenant_<id>` PostgreSQL login. Production worker requires `TENANT_ID` (passed to worker) and a matching `atlas_worker_<id>` login. Both use verified PostgreSQL TLS; the worker is tenant-scoped by the same `session_user` RLS policy.
- Compose binds the API to loopback by default, keeps PostgreSQL external/private, drops Linux capabilities, uses read-only containers, file-backed secrets, PID limits, and configurable CPU/memory limits. Resource defaults are starting values only and must be tuned with staging load tests.
- Worker supports graceful process cancellation and lease heartbeats.
- Task admission supports tenant-scoped `Idempotency-Key` replay for 24 hours; reuse with a different request body returns HTTP 409.
- Active tasks are quota-limited per tenant under a transaction-scoped advisory lock; worker concurrency is bounded and configurable (1–64).
- Worker claim/start and completion/failure transitions append audit events in the same database transaction as the state change.

## Mandatory before real customer traffic
1. Treat the bundled Compose file as a local/reference deployment only: its bundled PostgreSQL service does not enable TLS. For production, use a managed PostgreSQL endpoint or a separately hardened PostgreSQL deployment with TLS, mount its trusted CA into the API, set `NODE_ENV=production`, set `APP_ENV=production`, and use `sslmode=verify-full&sslrootcert=/run/secrets/postgres_ca` in the worker DSN (the worker enforces both settings in production mode). For the API, do not put any `sslmode`, `sslrootcert`, `sslcert`, or `sslkey` query parameter in its DSN: its TLS options and trusted CA are supplied explicitly through `DATABASE_SSL_CA`, preventing connection-string settings from replacing the verified CA configuration. Verify hostname validation and certificate rotation in the target environment.
2. Run `docker compose config` and inspect the rendered configuration for secrets and published ports.
3. Start from an empty test volume; verify legacy `atlas_api` and `atlas_worker` roles are development/integration-only and production API/worker logins are provisioned per tenant with no global-role memberships or `BYPASSRLS`.
4. Apply `db/migrations/002_idempotency.sql`, `003_tenant_active_quota.sql`, and `004_tenant_principal_rls.sql` to existing databases. Provision separate API and worker logins per tenant using `db/provision_tenant_role.sql` and `db/provision_worker_role.sql`; deploy one API and one worker instance with separate secret mounts per tenant. Run the PostgreSQL compromise tests and prove tenant A cannot read/write tenant B even after changing `app.tenant_id`, and cannot assume tenant B's role.
5. Add a committed npm lockfile and switch CI/container installs to `npm ci`; run dependency and container scans.
6. Complete tenant provisioning, membership administration, permission issuance/revocation, and audit administration in the identity provider. The development-only `ATLAS_TENANT_KEYS` map is not a production credential lifecycle.
7. Add TLS at a trusted ingress, WAF/network policy, secret manager, encrypted backups, restore drills, retention/deletion workflows and audit export. Schedule periodic deletion of expired idempotency records (for example, as a controlled database-owner maintenance job: `DELETE FROM idempotency_keys WHERE expires_at < now();`).
8. Run load, chaos, dependency, container-image and independent penetration tests; review findings and remediate them.
9. Define SLOs, paging, incident response, on-call ownership and data-processing agreements.

## Important RLS boundary and operational conditions
The production candidate binds RLS to `session_user`, which is the authenticated PostgreSQL login and cannot be changed by setting `app.tenant_id` or using ordinary `SET ROLE`. This protects a compromised API process only if each process receives exactly one tenant login, no credentials for other tenants, no owner/superuser credentials, and no membership in other tenant roles. Do not run a single multi-tenant API process with a map of tenant database passwords. The legacy `atlas_api` GUC policy is for development/integration only. This design still requires a real PostgreSQL compromise test, review of role memberships/ownership, and independent security review before approval.

## Bootstrap
For local development, copy `.env.example` to `.env`, replace every placeholder with independently generated random secrets, and set `ATLAS_TENANT_KEYS` to a JSON object of tenant IDs and unique keys. For production, use `.env.production.example`, set `TENANT_ID` (maximum 50 ASCII letters/digits/underscore/hyphen), and provision separate API and worker database logins. Example development key only:

```json
{"customer_001":"a-unique-random-secret-at-least-32-characters-long"}
```

The PostgreSQL init scripts run only when the data volume is first created. Existing databases must apply migrations `002`, `003`, and `004` as the database owner, then provision each tenant's API and worker logins from a protected admin environment before deploying this code. If credentials or bootstrap SQL change, plan a controlled role/migration operation; deleting a production volume is not an acceptable reset strategy.

## OIDC authentication (v0.4.3 candidate)

The production API now validates externally issued RS256 JWT access tokens against a configured JWKS endpoint. It checks signature, `iss`, `aud`, `exp`, optional `nbf`, tenant claim format, and explicit `tasks:read` / `tasks:write` permissions from `scope` or `permissions`. Configure `OIDC_ISSUER`, `OIDC_AUDIENCE`, `OIDC_JWKS_URL`, and optionally `OIDC_TENANT_CLAIM`. Both issuer and JWKS URLs must use HTTPS in production. The identity provider remains responsible for user authentication, MFA, client policy, tenant membership lifecycle, and issuing correctly scoped access tokens. This API validates tokens; it does not implement an interactive OIDC authorization-code client.

For Keycloak, configure an API audience mapper so access tokens contain `aud=atlas-api`, a tenant membership mapper that emits a trusted `tenant_id` claim, and a scope/permissions mapper that emits `tasks:read` and `tasks:write` only for authorized users. Do not derive `tenant_id` from user-controlled profile fields. Use short-lived access tokens and rotate signing keys through Keycloak's JWKS rotation. JWKS keys are cached for a bounded interval and refreshed once when an unknown `kid` is seen. Metrics bearer tokens support overlap rotation through `METRICS_TOKEN_PREVIOUS`.

The legacy `X-API-Key` mechanism is development-only. `NODE_ENV=production` requires OIDC configuration and never accepts the legacy key header.

**Security boundary in this candidate:** production RLS derives tenant identity from `session_user` and requires a dedicated per-tenant database login. The older shared `atlas_api` + `app.tenant_id` policy remains only for development. The per-tenant deployment model is not yet approved until the database compromise tests, secret/deployment isolation checks, and independent review pass.

## Deployment, backup, and recovery artifacts

`docker-compose.production.yml` is a standalone application stack template intended for an externally managed PostgreSQL database; it deliberately does not start the bundled development database. It requires per-tenant API and worker database logins provisioned with `db/provision_tenant_role.sql` and `db/provision_worker_role.sql`, migration 004 applied, and one shared `TENANT_ID` configured in the environment. Deploy separate Compose projects/environment files per tenant; do not reuse one API secret bundle across tenants. The API is bound to loopback so a separately managed ingress must terminate public TLS, enforce request limits, and forward only trusted traffic. Configure the file paths using `.env.production.example`; `api_database_url`, `worker_database_url`, `metrics_token`, and `postgres-ca.crt` are mounted as read-only Compose secrets rather than injected as plaintext environment values. The API and worker URL secret files must contain their respective per-tenant PostgreSQL DSNs; the worker DSN must point `sslrootcert` at `/run/secrets/postgres_ca`. Keep the source secret files outside version control. The worker connection string must authenticate as `atlas_worker_<tenant-id>` and use `sslmode=verify-full` and `sslrootcert=/run/secrets/postgres_ca`; the API loads the CA through `DATABASE_SSL_CA` and requires certificate validation.

`ops/backup-postgres.sh` creates a custom-format PostgreSQL dump, encrypts it to an age recipient, and writes a SHA-256 checksum beside the encrypted artifact. `ops/restore-drill.sh` verifies that checksum before decryption, requires `RESTORE_CONFIRM_ISOLATED=YES`, and requires `RESTORE_EXPECTED_DATABASE` to match the actual `current_database()` returned by the target connection. Before the destructive `pg_restore --clean`, it runs `pg_restore --list` to reject unreadable custom-format archives. It then restores and performs a basic row-count query. The local safety harness uses stub executables only; it does not prove PostgreSQL recovery, age cryptography, retention, RPO/RTO, or application-level consistency. Schedule them outside the application stack, store the age identity separately from backups, monitor backup freshness, and perform documented restore drills before launch.

The bundled `docker-compose.yml` remains a local/dev stack. It does not configure public TLS ingress, production database HA, encrypted backup storage, or managed secrets.
