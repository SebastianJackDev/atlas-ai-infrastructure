# Atlas AI Infrastructure — fourth execution pass

Date: 2026-12-21

## Decision

**NOT APPROVED FOR PRODUCTION.** This pass closes two local backup/restore safety gaps, but does not replace real PostgreSQL recovery drills or the blocked dependency/container gates.

## Changes made

- Backup creation now stages plaintext, encrypted output, and checksum files with restrictive permissions and atomic final moves. The checksum is generated over the encrypted artifact.
- Restore now requires `RESTORE_CONFIRM_ISOLATED=YES`, verifies the adjacent SHA-256 checksum before invoking decryption or PostgreSQL tools, and refuses missing or invalid checksum files.
- Added `ops/tests/backup-restore-safety.sh`, which uses stub executables to prove that a missing isolation confirmation and a checksum mismatch stop before decryption or database access.
- Added the safety test to `ops/preflight.sh` and documented the operator confirmation requirement.

## Checks run in this pass

- `sh -n ops/backup-postgres.sh ops/restore-drill.sh ops/tests/backup-restore-safety.sh` — PASS.
- `sh ops/tests/backup-restore-safety.sh` — PASS (isolation-confirmation rejection, checksum-mismatch rejection before decryption, and mocked backup/checksum/restore orchestration). The orchestration uses stubs and does not validate real PostgreSQL or age cryptography.
- `node --experimental-strip-types ops/auth-smoke.mjs` — PASS 6/6.
- `gofmt -l worker/cmd/worker` — PASS (no files reported).
- `sh ops/preflight.sh` — EXPECTED FAIL / NOT READY: Docker, PostgreSQL client, npm lockfile, and Go checksum file remain absent.
- `npm run check` — BLOCKED/FAIL: dependencies and Node type packages are not installed.
- `GOPROXY=off go test ./...` — BLOCKED/FAIL: required pgx checksum is unavailable.
- npm registry and Go proxy DNS lookup — FAIL in this environment; dependency lockfiles cannot be generated honestly offline.

## Five-stage gate status

1. Tenant isolation: migration, provisioning scripts, and SQL tests exist; **not run against PostgreSQL**.
2. Reproducible dependencies: **blocked**; `control-plane/package-lock.json` and `worker/go.sum` are absent.
3. Container build/runtime: **blocked**; Docker and Podman are absent.
4. Backup/restore: local fail-closed checks **pass**; actual encrypted backup, restore, integrity, retention, RPO, and RTO remain **not executed**.
5. Security/operations: JWT mocked-key smoke and local static checks pass; real IdP/JWKS, vulnerability scans, SBOM, alert delivery, load/chaos, and independent penetration testing remain **not executed**.

## Release blockers

- Run on a connected build runner to generate genuine npm and Go lock/checksum files and execute full TypeScript/Go tests.
- Replace `github.com/example/atlas-worker` with the organization's canonical Go module path before publishing.
- Run PostgreSQL 16+ migration and two-tenant API/worker isolation tests and retain raw logs.
- Build and exercise images with Docker BuildKit/Compose, including health, shutdown, secret, and TLS behavior.
- Execute encrypted backup and isolated restore drills with real PostgreSQL and age; record RPO/RTO and application-level data checks.
- Complete real OIDC/JWKS rotation/revocation tests, dependency/image/secret scans, SBOM, alert routing, load/soak/chaos, and independent penetration testing.

No customer data or public traffic is authorized.
