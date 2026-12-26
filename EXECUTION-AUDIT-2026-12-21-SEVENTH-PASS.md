# Atlas AI Infrastructure — seventh execution pass

Date: 2026-12-21
Candidate: v0.4.11 production API TLS configuration hardening

## Change implemented

The API previously accepted TLS query parameters in `DATABASE_URL` while also supplying a separate `ssl` object loaded from `DATABASE_SSL_CA`. With node-postgres, SSL parameters embedded in the connection string can replace separately supplied SSL options. That creates a configuration ambiguity at a security boundary.

Added `control-plane/src/db-config.ts` to validate the production API DSN before pool creation. It requires a PostgreSQL URL with a hostname, the exact `atlas_tenant_<TENANT_ID>` login, a safe tenant ID, and rejects `sslmode`, `sslrootcert`, `sslcert`, and `sslkey` in the API DSN. The API must use the CA mounted at `DATABASE_SSL_CA` with `rejectUnauthorized: true`. Added focused Vitest coverage and updated runbook/readiness documentation. Corrected the worker CA mount path in production docs to `/run/secrets/postgres_ca`.

## Checks executed in this workspace

- Production DB URL helper direct execution with Node 22 type stripping: PASS, 9 positive/negative assertions.
- `ops/tests/backup-restore-safety.sh`: PASS, 5 mocked orchestration/safety checks; not a real database or age cryptography drill.
- `ops/auth-smoke.mjs`: PASS, 6/6; uses local signing key and mocked JWKS fetch, not a live identity provider.
- Shell syntax (`sh -n` over `ops/*.sh`): PASS.
- YAML parsing: PASS for Compose, Prometheus, alert rules, and GitHub Actions workflow.
- JSON parsing: PASS for `control-plane/package.json`.
- Go formatting: PASS (`gofmt -l worker/cmd/worker` returned no files).
- `ops/preflight.sh`: FAIL-CLOSED / NOT READY. Docker, PostgreSQL client, npm lockfile, and Go checksum file are absent.
- `npm run check`: BLOCKED/FAILED because dependencies and Node type declarations are not installed (`node_modules` absent).
- `GOPROXY=off go test ./...`: BLOCKED because `worker/go.sum` and module cache are absent.

## Environment constraints

No Docker/Podman, `psql`, `pg_dump`, `pg_restore`, or `age` executable is available. npm registry and Go module proxy are inaccessible in this workspace. There is no configured Git remote or staging infrastructure available to execute the CI workflow remotely.

## Production decision

**NOT APPROVED FOR PRODUCTION.** No claim is made that the five release stages are complete. The two-tenant PostgreSQL test, real TypeScript/Go compilation and tests, container build/runtime, real encrypted backup/restore drill, load/chaos testing, and independent penetration/security scans remain unexecuted. Do not connect real customer data or expose public traffic until these gates pass with retained evidence.
