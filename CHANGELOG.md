## 0.4.15 — five-stage release gate contracts

- Expanded production Compose contract checks to cover both API and worker file-backed database secrets, per-tenant identity binding, shared PostgreSQL CA mounts, documented TLS paths, and loopback-only API publishing.
- Added a CI contract test requiring migration 004 and tenant isolation SQL plus TypeScript, Go race/vet, and dependency vulnerability gates.
- Wired both contract tests into the read-only preflight.
- Added an actionable five-stage staging/release execution plan with evidence requirements and explicit stop conditions.

## 0.4.14 — production Compose TLS contract validation
- Corrected the production-readiness guide so the worker DSN uses the actual mounted Compose secret path `/run/secrets/postgres_ca`.
- Added a static regression test that compares the worker Compose secret mount with the documented `sslrootcert` path.
- Made the preflight fail closed if `gofmt` is unavailable, rather than silently skipping the formatting gate.
- Production remains NOT APPROVED; external PostgreSQL, Docker, dependency, recovery, and assurance gates remain open.

## 0.4.13 — fail-closed release preflight
- Corrected a release-gate bug: missing `node_modules` and Go pgx module cache now cause preflight failure instead of merely printing a BLOCK message.
- Added minimum Node.js 22 and Go 1.23 checks and verifies that the Docker daemon is reachable, not just that the CLI exists.
- Replaced stale v0.4.6 verification summary with current v0.4.13 evidence and explicit environment limitations.
- Production remains NOT APPROVED; PostgreSQL, dependency lockfiles, container runtime, real recovery, and external assurance gates remain open.

## 0.4.11 — Production API TLS configuration hardening

- Added a pure production database-URL validator for PostgreSQL scheme, hostname, fixed tenant principal, and tenant-ID syntax.
- Rejects `sslmode`, `sslrootcert`, `sslcert`, and `sslkey` in the API DSN because node-postgres connection-string SSL parameters can override the separately supplied TLS options; the API must use its mounted CA through `DATABASE_SSL_CA`.
- Added focused positive/negative tests for the production API database URL contract.
- Clarified API-versus-worker TLS DSN requirements and corrected the worker CA mount path in production documentation.
- This is a security hardening candidate, not production approval; PostgreSQL, Docker, dependency, restore, and external security gates remain open.

## 0.4.10 — CI and restore workflow correction

- Corrected the worker CI lockfile assertion to check `go.sum` from the worker job's configured working directory.
- Synchronized the control-plane package version with the repository release candidate.
- Removed the unnecessary `pg_dump` prerequisite from restore-only workflows; backup creation continues to require `pg_dump`.
- Production remains NOT APPROVED until all external integration, recovery, supply-chain, and independent assurance gates pass.

## 0.4.9 — restore-safety hardening candidate

- Require an explicit expected restore database name and compare it with PostgreSQL `current_database()` before decryption or restore.
- Validate decrypted custom-format archives with non-destructive `pg_restore --list` before invoking `pg_restore --clean`.
- Expand local stub-based safety tests for target-name mismatch and unreadable archive rejection.
- Production remains NOT APPROVED until real PostgreSQL, dependency, container, recovery, and independent security gates pass.

# Changelog

## 0.4.12 — release-preflight evidence hardening
- Expanded the read-only preflight to check Docker Compose, PostgreSQL dump/restore tools, age, checksum tooling, non-empty dependency lockfiles, installed Node dependencies, and the Go pgx module cache.
- Synchronized the control-plane package version with this evidence-only candidate.
- Re-ran locally executable smoke and safety checks; full production gates remain blocked and no production approval is claimed.


## 0.4.8-execution-hardening-candidate
- Changed control-plane container builds to require `package-lock.json` and use `npm ci` in build and runtime stages.
- Changed worker container build to require `go.sum` before downloading modules.
- Changed CI to require committed dependency lock/checksum files, use `npm ci`, and use `go mod download` without silently mutating module state.
- Clarified that the legacy shared-role GUC spoofing SQL check is a development-only negative control; production isolation is separately tested with `session_user` tenant principals.
- Re-ran static checks and the OIDC smoke harness; dependency compilation, PostgreSQL, Docker, backup/restore, load, and independent security gates remain blocked or unexecuted.
- **Not approved for production.**

## 0.4.6-security-boundary-candidate
- Added PostgreSQL RLS policies bound to authenticated `session_user` for per-tenant API and worker logins.
- Added separate least-privilege provisioning scripts for `atlas_tenant_<id>` and `atlas_worker_<id>` roles.
- Production API and worker require one fixed tenant identity and matching PostgreSQL login; Compose passes a single `TENANT_ID` to both.
- Added two-tenant SQL compromise checks for GUC spoofing, row visibility, role membership, worker task isolation, and cross-tenant idempotency references.
- Added a composite `(tenant_id, task_id)` foreign key for idempotency records.
- Added a worker startup check for tenant-specific database identity and verified TLS.
- Updated threat model, ADR, runbook, and release gates. Production approval remains blocked pending real PostgreSQL and staging evidence.

## 0.4.5-security-hardening-candidate
- Hardened OIDC JWT parsing, issued-at/lifetime validation, JWKS key filtering, and RSA key-size enforcement.
- Expanded JWT authentication tests and added a direct smoke harness.
- Added a PostgreSQL negative-control assertion documenting the shared GUC spoofing weakness.
- No production approval: dependency lockfiles, scans, Docker/PostgreSQL integration, backup restore, load/chaos, and independent penetration testing remain unverified.

## 0.4.2-hardening-iteration
- Added fail-closed production startup policy: API refuses production mode until approved OIDC/JWT, RBAC, tenant membership, and credential lifecycle are implemented.
- Added PostgreSQL TLS verification requirements for API and worker production modes (for use after identity gates are completed).
- Changed Compose defaults to development mode; its bundled PostgreSQL service is explicitly not a production TLS topology.
- Updated production readiness and threat-model documentation.
- This iteration does not complete production identity, tenant isolation against API compromise, or external runtime validation.


## 0.4.1-review-candidate
- Added an evidence-based production release gate and explicit non-approval decision.
- Documented the limits of custom-GUC PostgreSQL RLS against a compromised API process.
- Clarified the remaining identity, supply-chain, recovery, observability, and operational gates.

## 0.2.0
- Corrected worker claim SQL ordering and typed no-row handling.
- Enforced retry-budget eligibility at claim time.
- Restricted task admission to the implemented `echo` handler.
- Added architecture invariants and API contract documentation.

## 0.1.0
- Initial control plane, Go worker, PostgreSQL schema, Compose setup, CI, tests, and operational docs.

## Hardened candidate (unreleased)
- Resolve tenant identity from unique per-tenant API keys; stop trusting `x-tenant-id`.
- Add PostgreSQL RLS policies and separate non-superuser API/worker roles.
- Require a separate bearer secret for Prometheus metrics.
- Bound request size, rate, DB pool wait, statement and query durations.
- Bind API to loopback by default, keep PostgreSQL private, and harden container runtime settings.
- Add PostgreSQL-backed RLS and API cross-tenant integration checks to CI.
- Add graceful worker cancellation and lease heartbeats.
- Document production gates and remaining RLS/key-management limitations.

## Hardened candidate iteration
- Aligned Node and Go toolchain declarations across package metadata, container builds, and CI.
- Added atomic worker audit events for successful completion, failed attempts/retries, and expired final-attempt leases.
- Added a weighted evidence-based production readiness scorecard; no production certification is claimed.
- Preserved safe client-error HTTP status codes and added malformed-JSON regression coverage.


## v0.3.0 — hardened iteration

### Admission integrity
- Added tenant-scoped 24-hour idempotency keys for task creation, including stable request hashing, safe replay, and conflict detection.
- Added a forward migration for databases initialized before the idempotency table existed.
- Added `task.started` audit events atomically with lease acquisition.
- Added Compose API readiness healthcheck and init/stop handling.
- Fixed metrics auth route matching when a query string is present; added a regression test.
- Aligned the Go build baseline to 1.25.


## v0.4.0 — production-hardening iteration
- Align Go toolchain baseline to 1.23 for reproducible builds on the available supported toolchain.
- Add bounded worker concurrency with configurable limits and explicit PostgreSQL pool sizing.
- Add tenant-scoped active-task admission quotas guarded by transaction-scoped advisory locks.
- Add a forward migration and partial index for active-task quota checks.
- Expand worker concurrency configuration unit tests.
- Production certification remains blocked on target-environment integration, security, recovery, and load evidence.

## 0.4.3 - production identity hardening candidate

- Added OIDC/JWKS RS256 access-token validation for production API requests.
- Added tenant claim and task permission enforcement, plus Keycloak-compatible setup documentation.
- Restricted legacy API-key authentication to non-production environments.
- Added metrics token overlap rotation support.
- Added OIDC authentication unit tests; seven direct Node runtime cases passed, while the Vitest suite remains blocked by unavailable dependencies.
- Added an explicit production startup hard block for the unresolved RLS/API-compromise boundary.
- Added a standalone external-PostgreSQL Compose template and encrypted backup/restore-drill scripts; these are not yet validated in a deployment environment.
