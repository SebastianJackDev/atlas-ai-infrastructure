# Staging validation attempt — 2026-12-26

## Scope and safety
Attempted the five requested production gates against the v0.4.15 source archive. No production credentials, customer data, remote infrastructure, or destructive database operations were used. This environment is not a provisioned staging host.

## Environment evidence
- Node.js: v22.16.0 — available.
- npm: 10.9.2 — available.
- Go: go1.23.2 linux/amd64 — available.
- Docker / Podman: unavailable.
- PostgreSQL client tools (`psql`, `pg_dump`, `pg_restore`): unavailable.
- `age`: unavailable.
- `control-plane/package-lock.json`: absent.
- `worker/go.sum`: absent.
- `control-plane/node_modules`: absent.
- Go module cache entry `github.com/jackc/pgx/v5@v5.7.2`: absent.

## Executed checks
| Check | Result | Qualification |
|---|---|---|
| `sh ops/tests/backup-restore-safety.sh` | PASS, 5 assertions | Uses stub executables; not a real database restore or cryptographic verification. |
| `node --experimental-strip-types ops/auth-smoke.mjs` | PASS, 6 assertions | Local key and mocked JWKS; not a live identity provider. |
| `sh ops/tests/production-compose-contract.sh` | PASS | Static contract test only. |
| `sh ops/tests/release-pipeline-contract.sh` | PASS | Static CI contract test only. |
| `sh -n ops/*.sh ops/tests/*.sh` | PASS | Shell syntax only. |
| PyYAML parse of Compose, Prometheus, alerts, and CI YAML | PASS | Syntax parsing only; no service startup. |
| `gofmt -l worker/cmd/worker` | PASS | Formatting only; no Go compilation or tests. |
| `sh ops/preflight.sh` | BLOCKED, exit 1 | Missing Docker, PostgreSQL tools, age, lockfiles, installed npm deps, and cached pgx module. |

## Dependency retrieval attempts
- `npm install --package-lock-only --ignore-scripts --no-audit --no-fund` did not complete before timeout; no lockfile was produced.
- From `worker/`, `GOPROXY=https://proxy.golang.org go mod download -x` failed because DNS/network access to `proxy.golang.org` was refused; no `go.sum` was produced.

## Five requested gates
1. **PostgreSQL RLS integration:** NOT RUN. No PostgreSQL server or client is available. Migration and tenant-isolation SQL must be applied and executed against an isolated PostgreSQL staging database using distinct tenant principals.
2. **npm and Go dependencies/tests:** BLOCKED. No registry/proxy connectivity; lockfile, Go checksums, node_modules, and pgx module are unavailable. Do not fabricate lockfiles or checksums.
3. **Docker staging build/runtime:** NOT RUN. Docker CLI/daemon are unavailable. No images or containers were built or started.
4. **Real backup/restore and RPO/RTO:** NOT RUN. No PostgreSQL dump/restore tools or age binary; no isolated restore target. RPO/RTO are therefore unmeasured.
5. **Penetration, load, resilience, monitoring/alert routing:** NOT RUN. No deployed staging endpoint, test credentials, traffic generator, failure-injection environment, or alert receiver was supplied.

## Release decision
**NOT APPROVED FOR PRODUCTION.** This report records an execution attempt and its blockers; it is not a certification. Continue only in a dedicated staging environment with synthetic data. Never point restore drills or failure-injection tests at production.

## Evidence needed to resume
- A reachable isolated PostgreSQL 16+ staging database and tenant-specific test principals.
- A runner with Docker Engine and Compose, Node 22+, Go 1.23+, PostgreSQL client tools, and age.
- Outbound access to npm registry and Go module proxy, or a trusted internal mirror.
- A disposable restore database and approved backup artifact/key material.
- Explicitly scoped staging URLs/credentials, load-test limits, authorized penetration-test scope, and an alert destination.
