# Atlas AI Infrastructure — hardening iteration report

## Changes in this iteration
- Added per-tenant active-task quotas with transaction-scoped advisory locks and an index/migration for existing databases.
- Added configurable bounded worker concurrency (1–64) and sized the worker PostgreSQL pool to support concurrent heartbeats.
- Aligned the Go baseline to 1.23 across module, CI and Docker images.
- Worker claim/start and task completion/failure now update task state and append the corresponding audit event in one database transaction.
- Added tenant-scoped 24-hour API admission idempotency with normalized request hashing, safe replay, and 409 on conflicting key reuse.
- Added a forward SQL migration for existing databases and integration coverage for idempotent replay/conflict behavior.
- Worker retry scheduling and expired final-attempt lease failures are represented in the audit log.
- Worker failure text is bounded to 2,048 Unicode characters before persistence.
- Metrics authentication now matches the route path independently of query strings, preventing a query-string path from falling through to tenant API-key authentication; added a regression test.
- Fastify error handling preserves expected 4xx statuses (including malformed JSON and rate limits) without leaking internal error details; added a regression test.
- Added `docs/production-scorecard.md` with a 100-point evidence-based rubric and explicit non-certification status.
- Updated architecture documentation to reflect API-key-derived tenant identity and atomic worker audit transitions.

## Checks actually performed
- Archive extraction and repository inventory.
- JSON parsing of `control-plane/package.json`; bumped the API package to v0.4.0.
- YAML parsing of `docker-compose.yml` and the GitHub Actions workflow.
- Static assertions for loopback-only API publishing, private PostgreSQL service, read-only containers, forced RLS, tenant-scoped idempotency, worker audit insert policy, and metrics route authentication.
- `gofmt` formatting check on the Go worker.
- Parsed Compose and GitHub Actions YAML; statically verified loopback-only API publishing, unpublished PostgreSQL, read-only API/worker containers, tenant quota settings, worker concurrency settings, advisory-lock quota enforcement, and migration inclusion in CI.

## Checks not completed (environment blockers)
- `npm install` timed out; offline package-lock generation failed because required packages are not cached.
- TypeScript check was attempted but dependencies and Node type declarations were unavailable, so it did not pass. The implementation has not yet been compiler-verified.
- Go tests remain unverified: the available Go 1.23 toolchain now matches `go.mod`, but the `pgx` dependency has no cached module checksum and cannot be downloaded in this environment. The test command stops before compilation.
- No `package-lock.json` could be generated because the package registry request timed out; npm installs are therefore not yet lockfile-reproducible.
- Docker and PostgreSQL executables are absent; no Compose validation, image build, schema execution, RLS integration, or API/DB integration test was possible.
- No load, soak, chaos, restore, dependency-vulnerability, container, secret, or penetration test was run. Idempotency and tenant-isolation integration tests were added but not executed in this environment.

## Release decision
This artifact is a hardened engineering candidate only. It is **not production-ready and is not rated 100/100**. Do not use it for real customer data until all mandatory production gates pass in a representative target environment. See `docs/production-readiness.md` and `docs/production-scorecard.md`.

## v0.4.3 follow-up work
- Added an OIDC RS256/JWKS access-token validator with issuer, audience, expiration, not-before, tenant claim, and task permission checks. Production requires HTTPS for issuer/JWKS endpoints; static API keys remain development-only.
- Added unit tests for valid and invalid token cases. A direct Node 22 runtime harness independently executed five positive/negative authentication checks successfully.
- Added Keycloak-compatible setup guidance, production compose template for external PostgreSQL, and encrypted backup/restore-drill scripts.
- Kept an explicit production startup hard block because a compromised API process can set the shared `app.tenant_id` PostgreSQL GUC. This architectural issue is not safely solved by documentation or application-only code.
- Attempted npm lockfile generation; it timed out online and failed offline because packages are not cached. `go mod download` failed because the Go module proxy is unreachable. Full TS tests/build, Go tests, Docker/PostgreSQL integration, scans, restore drills, load/chaos and penetration tests remain unverified.


## v0.4.6 security boundary follow-up
- Added forced RLS policies deriving tenant identity from authenticated PostgreSQL `session_user` for dedicated `atlas_tenant_<tenant>` logins.
- Added role provisioning that rejects unsafe tenant IDs/short passwords, unexpected role memberships, and database-object ownership. Tenant logins are non-superuser, non-creator, non-replication, and `NOBYPASSRLS`.
- Production API now requires one fixed tenant identity and exact matching database login; OIDC tenant mismatch is rejected. Compose and production environment template carry the fixed tenant ID.
- Added a two-tenant SQL test for GUC spoofing, role-membership isolation, row visibility, cross-tenant insert denial, and cross-tenant idempotency foreign-key denial. CI is wired to provision both roles and run the test, but PostgreSQL was not available locally so it was not executed here.
- Direct OIDC smoke test passed 6/6 using Node 22 native TypeScript stripping. Shell syntax, Go formatting, package JSON parsing, and YAML parsing passed.
- npm registry access timed out; no `package-lock.json` was generated. Go module proxy DNS was unavailable; no `go.sum` was generated. TypeScript compile was attempted but blocked by missing dependencies/type declarations. Docker/PostgreSQL, backup restore, load/chaos, dependency/container scans, and independent penetration testing remain unexecuted.

Release decision remains NOT APPROVED FOR PRODUCTION.

- Added initial Prometheus alert rules for API scrape availability and authentication-failure spikes. Alert delivery, worker/database/backup metrics, tracing, and approved SLOs remain deployment gates.
