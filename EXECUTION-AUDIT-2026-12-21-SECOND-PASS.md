# Atlas AI Infrastructure — second execution pass

## Decision

**NOT APPROVED FOR PRODUCTION.** This pass improves reproducibility and records verified checks only. No customer data or public production traffic is permitted.

## Source and scope

Started from `v0.4.7-execution-audit-candidate.zip`, which contains the v0.4.6 application candidate plus the first execution audit. The archive passed `unzip -t` before editing.

## Corrections to the first-pass interpretation

- `db/migrations/004_tenant_principal_rls.sql` is present in the source archive; it was not missing.
- `db/tests/tenant-isolation.sql` is present. It intentionally demonstrates the weakness of the legacy development-only `atlas_api` GUC policy, then tests dedicated `atlas_tenant_<tenant>` and `atlas_worker_<tenant>` session principals.
- The presence of the migration and test does not mean PostgreSQL executed them. This environment has no `psql`, PostgreSQL server, Docker, or Podman.

## Changes in this pass

- Control-plane Docker build/runtime stages now use `npm ci` and require the committed `package-lock.json`.
- Worker Docker build now copies and requires the committed `go.sum` before `go mod download`.
- CI now fails explicitly if either lock/checksum file is absent, uses `npm ci`, and uses `go mod download` rather than silently generating dependency state with `go mod tidy`.
- SQL test comments now label the shared `atlas_api` GUC spoofing check as a development-only negative control and distinguish it from production tenant-principal checks.
- ADR 0003 documents that distinction.

## Checks executed in this pass

| Check | Result | Evidence |
|---|---|---|
| ZIP integrity of input artifact | PASS | `unzip -t` reported no errors. |
| OIDC smoke harness | PASS (6/6) | Executed with Node 22 using generated local RSA key and mocked JWKS fetch. |
| Shell syntax | PASS | `sh -n` on `ops/*.sh`. |
| YAML parsing | PASS | All YAML files parsed with PyYAML. |
| JSON parsing | PASS | `package.json` and JSON configs parsed. |
| Go formatting | PASS | `gofmt -l worker/cmd/worker` returned no files. |
| npm lockfile generation | BLOCKED | `npm install --package-lock-only --ignore-scripts --no-audit --no-fund` timed out; no lockfile was produced. |
| Go checksums | BLOCKED | `go mod tidy` failed resolving `proxy.golang.org` due DNS/network refusal; no go.sum was produced. |
| TypeScript build/tests | NOT RUN | No installed dependencies; network unavailable. |
| Go tests | BLOCKED | `go test ./...` was attempted and failed because `go.sum` has no pgx checksum entry. Race/vet/govulncheck remain unrun. |
| PostgreSQL migration and tenant RLS tests | NOT RUN | No PostgreSQL client/server. |
| Docker image build/Compose runtime | NOT RUN | No Docker/Podman. |
| Backup/restore | NOT RUN | No pg_dump/pg_restore/age or database target. |
| Load/chaos/pentest | NOT RUN | No staging environment or independent security tester. |

## Remaining release blockers

1. Generate and commit a real npm package lock and Go module checksums in a network-enabled build environment; run npm ci, TypeScript build/tests, Go tests/race/vet, and vulnerability checks.
2. Execute all SQL migrations and `db/tests/tenant-isolation.sql` on PostgreSQL 16+ with two tenant API and worker roles; retain logs.
3. Build and run both Docker images with file-mounted secrets and verified TLS; validate health, shutdown, and per-tenant credential isolation.
4. Perform encrypted backup and isolated restore drills; measure RPO/RTO and validate application invariants.
5. Run representative load/soak, failure/chaos, container/dependency/secret scans, SBOM generation, and independent penetration testing; close findings and prove alert delivery.

