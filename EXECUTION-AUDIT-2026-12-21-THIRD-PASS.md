# Atlas AI Infrastructure — third execution pass

Date: 2026-12-21

## Decision

**NOT APPROVED FOR PRODUCTION.** This pass does not authorize customer data or public traffic. Missing infrastructure and dependency artifacts prevent completion of critical gates.

## Changes made in this pass

- Aligned `control-plane/package.json` version with the v0.4.8 candidate.
- Updated README release metadata and corrected its stale description of the production tenant boundary: the candidate now implements per-tenant PostgreSQL principals and `session_user` RLS, but that boundary remains unverified against a real PostgreSQL instance.
- Re-ran available local checks and captured current failures below.

## Five-stage production gate

| Stage | Current result | Evidence / remaining work |
|---|---|---|
| 1. Tenant isolation and database security | IMPLEMENTED, NOT VERIFIED | Migration `004_tenant_principal_rls.sql`, API/worker role provisioning, and two-tenant SQL tests exist. No PostgreSQL server/client is installed, so migrations and compromise tests were not executed. Run on PostgreSQL 16+ with two API and two worker tenant principals; retain SQL logs. |
| 2. Reproducible dependencies and application tests | BLOCKED | `package-lock.json` and `go.sum` are absent. Offline npm lock generation failed with `ENOTCACHED`; network access is unavailable. `npm run check` failed because TypeScript/Vitest/Node types and runtime packages are not installed. `go test ./...` failed due missing pgx checksum. Do not fabricate lockfiles. |
| 3. Container build and runtime | BLOCKED | Neither Docker nor Podman is installed. Dockerfiles and CI require real lock/checksum files and deterministic installs, but image build, startup, health, shutdown, secret mounts, and TLS were not exercised. |
| 4. Backup and restore / disaster recovery | NOT EXECUTED | `pg_dump`, `pg_restore`, `age`, and PostgreSQL are unavailable. Shell syntax passes only; no encrypted backup, isolated restore, integrity check, retention test, or measured RPO/RTO exists. |
| 5. Security, observability, load, and operations | PARTIAL / NOT VERIFIED | JWT smoke harness passes 6/6 using a local RSA key and mocked JWKS fetch. YAML/JSON parsing, shell syntax, and Go formatting pass. No real IdP/JWKS rotation, dependency/container/secret scan, SBOM, alert delivery, load/soak/chaos/failover, or independent penetration test was run. |

## Commands executed in this pass

- `sh ops/preflight.sh` — **BLOCKED / NOT READY**: Docker CLI, PostgreSQL client, npm lockfile, and Go checksum file missing. Migration and role-provisioning files found; shell syntax and Go formatting pass.
- `node --experimental-strip-types ops/auth-smoke.mjs` — **PASS 6/6**: valid token accepted; wrong audience, missing `iat`, excessive lifetime, future `iat`, and missing permission rejected.
- `sh -n ops/*.sh` — **PASS** for all ops shell scripts.
- PyYAML parse — **PASS** for Compose, Prometheus, alerts, and CI YAML files.
- JSON parse — **PASS** for TypeScript config and package manifest.
- `gofmt -l worker/cmd/worker` — **PASS**, no files reported.
- `npm run check` — **FAIL/BLOCKED** because dependencies are not installed; compiler reports unresolved imports and Node types.
- `go test ./...` — **FAIL/BLOCKED** because `go.sum` has no checksum for `github.com/jackc/pgx/v5`.
- `npm install --package-lock-only --ignore-scripts --no-audit --no-fund --offline` — **FAIL/BLOCKED** with `ENOTCACHED`; registry metadata is not cached.

## Additional release blockers

- `worker/go.mod` still uses the placeholder module path `github.com/example/atlas-worker`; replace it with the organization's canonical module path before publishing/building externally.
- The OIDC smoke harness mocks JWKS retrieval; configure and test a real identity provider, key rotation, tenant membership lifecycle, permission revocation, and incident response.
- Pin base images by immutable digest and run dependency, image, secret, and license scans.
- Configure and test alert routing, dashboards, tracing, on-call ownership, SLO/error budgets, quota/fairness behavior, graceful shutdown, and failover.

## Required next execution environment

A network-enabled, isolated staging environment with PostgreSQL 16+, Docker BuildKit/Compose, npm registry and Go module proxy access, `pg_dump`/`pg_restore`, `age`, a real OIDC test tenant, and permission to run load and security tests. Generate genuine lockfiles there, run the complete CI and recovery/security suite, and attach raw outputs before changing the release decision.
