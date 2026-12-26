# Execution audit — 2026-12-26, tenth pass (v0.4.14)

## Scope
Reviewed the v0.4.13 archive in the current runtime and applied two targeted release-engineering corrections. This pass does not claim production readiness.

## Changes
- Corrected `docs/production-readiness.md`: the worker DSN CA path now matches the Compose secret target `/run/secrets/postgres_ca` (the previous `/run/secrets/postgres-ca.crt` path did not match the mounted secret name).
- Added `ops/tests/production-compose-contract.sh` to prevent drift between the production worker secret mount and its documented `sslrootcert` path.
- Added that contract test to `ops/preflight.sh`.
- Changed preflight to fail closed when `gofmt` is unavailable instead of silently skipping the Go formatting check.
- Synchronized the package/repository release metadata to v0.4.14.

## Verification on 2026-12-26
- `sh -n ops/*.sh ops/tests/*.sh`: PASS.
- `sh ops/tests/backup-restore-safety.sh`: PASS, 5 assertions using stubs only.
- `sh ops/tests/production-compose-contract.sh`: PASS.
- `node --experimental-strip-types ops/auth-smoke.mjs`: PASS, 6 assertions using a local RSA key and mocked JWKS fetch.
- `gofmt -l worker/cmd/worker`: PASS, no files reported.
- `node -e` JSON parse of `control-plane/package.json`: PASS.
- PyYAML parse of production/dev Compose, CI, Prometheus, and alert YAML: PASS if parser available.
- `./ops/preflight.sh`: expected NOT READY / exit 1; Docker, PostgreSQL client tools, `age`, npm lockfile/dependencies, Go checksum file, and exact pgx v5.7.2 cache are absent.
- TypeScript/Go compilation, PostgreSQL integration, Docker runtime, and real backup/restore remain blocked by unavailable dependencies/services.

## Decision
**NOT APPROVED FOR PRODUCTION.** No customer data. Complete the mandatory staging, recovery, security, and load gates before release.
