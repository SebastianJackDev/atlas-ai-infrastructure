# Production release gate — v0.4.15 preflight fail-closed hardening candidate

**Decision: NOT APPROVED FOR PRODUCTION. Do not connect real customer data or expose this service to public traffic.**

This candidate implements per-tenant API and worker PostgreSQL principals with `session_user`-bound RLS, hardens OIDC JWT/JWKS validation, and adds database compromise tests. External infrastructure tests have not run.

## v0.4.15 five-stage release gate corrections

- Preflight now fails closed when Node.js is older than 22, Go is older than 1.23, the Docker daemon is unreachable, npm dependencies are absent, or the pgx module cache is absent. Previously the dependency-cache checks printed BLOCK but did not affect the final exit status.
- The legacy `FINAL-VERIFICATION.txt` was replaced with current v0.4.15 evidence and explicitly labels mock-only checks.

## v0.4.6 security-boundary changes retained in v0.4.8

- Added `db/migrations/004_tenant_principal_rls.sql`: row policies for production tenant logins derive tenant identity from PostgreSQL `session_user`, not an application-controlled GUC.
- Added `db/provision_tenant_role.sql` and `db/provision_worker_role.sql` to provision separate least-privilege API and worker logins from the database-owner plane.
- Production API and worker require one `TENANT_ID`; API checks the `atlas_tenant_<id>` username and OIDC tenant claim, while worker checks the `atlas_worker_<id>` username and verified TLS.
- Production Compose requires the fixed tenant ID and mounts database DSNs, metrics token, and CA as read-only file-backed secrets. Deployment must run one API and one worker instance with separate secret mounts per tenant; do not mount credentials for multiple tenants into either process.
- CI provisions two API and two worker tenant roles and attempts to prove that tenant A cannot switch the GUC, assume tenant B's role, or process tenant B's tasks. This test is defined but was not executed in this workspace.
- The legacy `atlas_api` GUC policy and global `atlas_worker` role remain only for development/integration compatibility. Production Compose mounts DB DSNs, metrics token, and CA as read-only file-backed secrets, and applies configurable CPU/memory/PID limits.

## Evidence from this workspace (2026-12-22)

| Gate | Result | Evidence |
|---|---|---|
| Source ZIP archive integrity | PASS | v0.4.11 input archive passed `unzip -t`; v0.4.15 output archive checked after packaging |
| v0.4.15 preflight fail-closed behavior | PASS | Missing lockfiles, installed dependencies, pgx cache, and required infrastructure now produce a nonzero preflight result |
| TypeScript / Go build tests | BLOCKED | `npm run check` cannot resolve absent npm packages; `go test ./...` lacks pgx go.sum entries |
| OIDC direct smoke harness | PASS | `node --experimental-strip-types ops/auth-smoke.mjs`: 6/6 positive/negative checks |
| Shell script syntax | PASS | `sh -n` across `ops/*.sh` |
| Go formatting | PASS | `gofmt -l worker/cmd/worker` returned no files |
| Package JSON parsing | PASS | Node JSON.parse on control-plane/package.json |
| Compose/CI/Prometheus YAML parsing | PASS | Python PyYAML parsed all five files |
| Tenant principal RLS implementation | IMPLEMENTED / NOT EXECUTED | Migration 004 and two-tenant test added; no PostgreSQL client/server available |
| Production API/worker fixed-tenant binding | IMPLEMENTED / NOT COMPILED | API and Go worker validate their one-tenant DB principal; compiler/tests blocked by missing dependencies |
| npm lockfile | BLOCKED | npm registry DNS/request timed out; no package-lock.json committed |
| Go dependency checksums | BLOCKED | `go mod tidy` could not resolve proxy.golang.org; no go.sum committed |
| Docker / Compose runtime | BLOCKED | Docker CLI unavailable |
| PostgreSQL migrations and integration | BLOCKED | psql/PostgreSQL unavailable |
| Backup / restore execution | NOT RUN | Only the stub-based safety harness ran; requires provisioned PostgreSQL and real age keys |
| Load / soak / chaos / failover / penetration | NOT RUN | Requires representative staging and independent testing |

## Changes in v0.4.6

- OIDC retains strict `iat`, lifetime, clock-skew, canonical base64url, JWKS RSA signing-key, and minimum key-size validation.
- Production API and worker use separate dedicated PostgreSQL logins per tenant; API checks the OIDC tenant against its fixed deployment tenant, worker DB access is tenant-filtered by RLS.
- RLS policies for production tenant logins use `session_user`; changing `app.tenant_id` cannot switch the tenant. Role provisioning refuses unsafe memberships and object ownership.
- Idempotency records now have a composite tenant/task foreign key to prevent cross-tenant task references.
- CI is wired to provision two API and two worker tenant roles and run the compromise SQL test; execution is still blocked locally by missing PostgreSQL.
- Authentication tests now cover missing/future `iat` and excessive token lifetime.
- PostgreSQL tenant-isolation SQL retains a negative control for the development-only shared `atlas_api` GUC path and adds production-principal checks for GUC spoofing, role membership, and cross-tenant references.

## Existing safeguards retained from v0.4.3

- OIDC RS256/JWKS token validation with issuer, audience, expiry, not-before, tenant claim, and permission checks.
- Development API keys are not accepted as a production authentication strategy.
- Metrics endpoint has a separate bearer token with overlap support for rotation.
- Production API and worker now require per-tenant PostgreSQL logins and bind RLS to `session_user`; shared `atlas_api` / `atlas_worker` logins remain development-only. The DB compromise tests have not yet run.
- Production database TLS requires a readable CA and certificate verification. Worker production mode also requires verified TLS.
- Backup/restore local safety harness passes, including isolation confirmation, exact target database-name matching, checksum rejection, and non-destructive archive readability validation; real PostgreSQL/age recovery remains unexecuted. Prometheus alert rules now cover API scrape availability and authentication-failure spikes; Alertmanager routing and worker/DB/backup metrics remain deployment work.

## Mandatory work before approval

1. **Tenant isolation verification:** run migration 004 and the two-tenant API/worker compromise tests on PostgreSQL 16; verify separate secret mounts, no cross-tenant role memberships, and no shared multi-tenant API/worker process. Neither process may receive database-owner or other-tenant credentials.
2. **Identity lifecycle:** configure IdP MFA, tenant membership lifecycle, permission issuance/revocation, admin audit, JWKS rotation drills, and incident revocation procedures.
3. **Reproducible dependencies:** generate and commit `control-plane/package-lock.json` and `worker/go.sum` in a network-enabled, reviewed build; then switch Docker/CI to `npm ci`; pin container images by digest.
4. **Database verification:** run all migrations on a clean PostgreSQL instance; run restricted-role integration tests for tasks, audit, and idempotency; test backup restore and retention/deletion.
5. **Operations:** configure managed secret delivery, TLS on every hop, tracing, approved SLOs/error budgets, Alertmanager routing, dashboards, worker/DB/backup alerts, quotas/fairness, on-call ownership, RPO/RTO, graceful shutdown, and failover procedures.
6. **Assurance:** run unit/integration tests, `go test -race ./...`, `go vet ./...`, `govulncheck ./...`, `npm audit`, image/secret scans, load/soak/chaos/failover, and independent penetration testing. Retain raw reports and remediate all critical/high findings.

## Run the local preflight

```sh
./ops/preflight.sh
```

The script is read-only and checks tool/dependency prerequisites plus shell and Go formatting. A passing preflight is not production approval. A blocked result is expected in environments without Docker, PostgreSQL, or dependency caches.

## Release policy

Only mark a gate PASS when the exact command, versioned environment, target topology, artifact, and result are retained. Do not convert missing evidence into a pass or publish a numeric readiness score while any critical security/reliability gate is open.


## v0.4.8 execution-hardening changes

- Container builds now require committed dependency lock/checksum files and use deterministic install/download commands (`npm ci`, `go mod download`).
- CI explicitly blocks if `control-plane/package-lock.json` or `worker/go.sum` is missing instead of allowing dependency state to be generated implicitly.
- The SQL negative control for the legacy shared development role is labeled as development-only; production principal checks remain distinct.
- Second-pass execution report: `EXECUTION-AUDIT-2026-12-21-SECOND-PASS.md`.

## v0.4.15 workspace verification (2026-12-26)

- `sh -n ops/*.sh ops/tests/*.sh`: PASS.
- `sh ops/tests/backup-restore-safety.sh`: PASS, 5 assertions using stubs only.
- `sh ops/tests/production-compose-contract.sh`: PASS.
- `sh ops/tests/release-pipeline-contract.sh`: PASS.
- `node --experimental-strip-types ops/auth-smoke.mjs`: PASS, 6 assertions using a local RSA key and mocked JWKS fetch.
- YAML parsing for dev/production Compose, CI, Prometheus, and alerts: PASS; package JSON parsing: PASS.
- `gofmt -l worker/cmd/worker`: PASS, no files reported.
- `./ops/preflight.sh`: exit 1 as expected; Docker, PostgreSQL client tools, `age`, npm lockfile/dependencies, Go checksum file, and exact pgx v5.7.2 cache are absent.
- TypeScript/Go compilation, PostgreSQL integration, Docker runtime, and real backup/restore remain blocked or unexecuted.
