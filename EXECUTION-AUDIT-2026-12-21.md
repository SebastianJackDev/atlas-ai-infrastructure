# Atlas AI Infrastructure — execution audit (2026-12-21)

## Decision

**NOT APPROVED FOR PRODUCTION.** This audit does not certify production readiness. Do not connect real customer data or expose the service to public traffic.

## Source artifact

- Audited source: `atlas-ai-infrastructure-v0.4.6-per-tenant-security-candidate.zip`
- SHA-256: `3404747032d861c64fe567d03d5ea7ff14a365d62b08daa848296a7bb1b8617e`
- Archive integrity: `unzip -t` passed; no corrupt entries.

## Checks executed in this workspace

| Check | Result | Evidence / limitation |
|---|---|---|
| Archive integrity | PASS | `unzip -t` reported no errors. |
| OIDC/JWT smoke harness | PASS (6/6) | Valid RS256 token accepted; wrong audience, missing `iat`, excessive lifetime, future `iat`, and missing permission rejected. Uses generated local test key and mocked JWKS fetch; not a live IdP/JWKS test. |
| Shell syntax | PASS | `sh -n` passed for all three `ops/*.sh` scripts. |
| Go formatting | PASS | `gofmt -l worker/cmd/worker` returned no files. This is not a compile/test. |
| `package.json` parse | PASS | Node JSON parse succeeded. |
| YAML parse | PASS (5 files) | Both Compose files, CI workflow, Prometheus config, and alert rules parsed with PyYAML. This is not `docker compose config` validation. |
| Release preflight | BLOCKED (expected) | Reports Docker CLI, PostgreSQL client, npm lockfile, and Go checksum file missing. |
| npm lockfile generation | BLOCKED | `npm install --package-lock-only --ignore-scripts --no-audit --no-fund` timed out; no `package-lock.json` was created. |
| Go dependency resolution | BLOCKED | `go mod tidy` could not resolve `proxy.golang.org` (DNS/network refused); no `go.sum` was created. |
| TypeScript typecheck/build/unit tests | NOT RUN | Dependencies unavailable; no successful compiler or Vitest run. |
| Go tests/race/vet/govulncheck | NOT RUN | pgx dependency unavailable; no compile or runtime evidence. |
| PostgreSQL migrations and tenant-isolation SQL | NOT RUN | No `psql` or PostgreSQL server in this environment. SQL files are present but not executed. |
| Docker image build / Compose runtime | NOT RUN | Docker CLI unavailable. YAML parsing is not an image build or runtime test. |
| Backup / restore drill | NOT RUN | `pg_dump`, `pg_restore`, PostgreSQL, `age`, and restore target not provisioned. Only shell syntax was checked. |
| Load / soak / chaos / failover | NOT RUN | No representative staging environment or workload evidence. |
| Dependency/container/secret scans, SBOM, independent penetration test | NOT RUN | Tooling and/or external review environment not available. |

## Security review notes

- The candidate's production design uses a fixed tenant identity and dedicated `atlas_tenant_<id>` / `atlas_worker_<id>` database logins, with RLS based on `session_user`. This is materially stronger than trusting an application-settable tenant GUC, provided each deployed API/worker process receives credentials for exactly one tenant and no shared secret bundle.
- The presence of `db/tests/tenant-isolation.sql` is not proof of isolation. It must run against the actual supported PostgreSQL version in CI and staging, with retained logs/results.
- `ops/backup-postgres.sh` and `ops/restore-drill.sh` exist. Syntax validation does not prove backup integrity, key custody, offsite retention, RPO/RTO, restore correctness, or application-level consistency.
- The production Compose file is a deployment template. It was not normalized by Docker Compose, built, started, health-checked, or tested with real mounted secrets and a TLS PostgreSQL endpoint.
- The API's `echo` task handler remains a deterministic demo; no production LLM/provider integration or external side-effect idempotency/outbox was demonstrated.

## Remaining mandatory gates

1. Provide a connected CI/staging runner with PostgreSQL 16 (or the exact supported version), execute all migrations and `db/tests/tenant-isolation.sql`, and retain passing evidence for two or more tenants.
2. Restore network/package access, generate and commit a real `control-plane/package-lock.json` and `worker/go.sum`, then pass TypeScript build/typecheck/Vitest, Go tests including `-race`, vet, and vulnerability checks.
3. Validate production Compose with Docker, build both images, run as non-root/read-only with real file-backed secrets, and verify TLS, health checks, shutdown, and per-tenant credential separation.
4. Execute encrypted backup and isolated restore drills; verify application invariants and document measured RPO/RTO, retention, offsite storage, and key recovery.
5. Run representative load/soak, failover/chaos, dependency/container/secret scans, SBOM generation, and an independent penetration test; close findings and establish alert delivery, tracing, and approved SLOs.

## Safe-use boundary

Until all mandatory gates pass, use only isolated staging and synthetic data. This audit package is an execution record, not a production approval or a 100/100 score.
