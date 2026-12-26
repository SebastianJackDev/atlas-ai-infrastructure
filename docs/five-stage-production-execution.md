# Five-stage production execution plan — v0.4.15

**Current decision: NOT APPROVED FOR PRODUCTION.** This plan is an execution checklist, not evidence that the external gates have passed. Run it only in an isolated staging environment with synthetic data.

## Stage 1 — Tenant isolation and database security

1. Provision a disposable PostgreSQL 16 instance and a database-owner account used only for migrations.
2. Apply `db/000_roles.sql`, `db/001_init.sql`, migrations `002`, `003`, and `004` in order.
3. Provision two API principals and two worker principals using the scripts in `db/`.
4. Execute `db/tests/tenant-isolation.sql`.
5. Verify API tenant A and worker tenant A cannot read, mutate, claim, or complete tenant B rows; verify GUC spoofing and role escalation are rejected.

**Evidence required:** PostgreSQL version, migration logs, role membership/privilege output, raw SQL test output, and redacted connection configuration. Stop on any cross-tenant visibility or privilege leak.

## Stage 2 — Reproducible dependencies and application tests

From a network-enabled, reviewed build environment, generate and commit the npm lockfile and Go checksums; do not hand-author either file. Then run:

```sh
cd control-plane && npm ci && npm run check && npm run build && npm audit --audit-level=high
cd ../worker && go mod download && go test -race ./... && go vet ./...
go install golang.org/x/vuln/cmd/govulncheck@latest
govulncheck ./...
```

**Evidence required:** committed lockfiles, tool versions, complete test logs, and vulnerability reports. Stop on unresolved critical/high vulnerabilities or failing tests.

## Stage 3 — Container build and runtime validation

1. Validate production Compose configuration with the real deployment environment file: `docker compose --env-file .env.production -f docker-compose.production.yml config`.
2. Build both images and inspect their users, capabilities, mounts, ports, health checks, and resource limits.
3. Start one isolated tenant stack; verify API readiness, worker database connectivity, graceful shutdown, restart behavior, and that the API is not publicly bound directly.
4. Scan images and secrets; pin base images by reviewed digest before release.

**Evidence required:** Compose config output with secrets redacted, image digests, scan reports, runtime health output, and deployment topology. Stop on privileged containers, leaked secrets, or unverified TLS.

## Stage 4 — Backup, restore, and disaster recovery

1. Create an encrypted backup using `ops/backup-postgres.sh` with real PostgreSQL and `age` binaries and managed keys.
2. Verify checksum and archive readability.
3. Restore only to a disposable isolated database using `ops/restore-drill.sh` and its explicit target-database confirmation.
4. Run schema, tenant-boundary, row-count, and application smoke checks against the restored database.
5. Measure actual RPO/RTO; test key recovery and retention/deletion procedures.

**Evidence required:** backup checksum, encryption key identifier (never the key), restore logs, integrity queries, measured RPO/RTO, and operator identity. Mock-based safety tests do not satisfy this gate.

## Stage 5 — Security, performance, and operations approval

1. Configure IdP MFA, tenant membership lifecycle, permission revocation, audit retention, and JWKS rotation/revocation drills.
2. Configure TLS on every hop, secret-manager delivery, metrics, tracing, dashboards, Alertmanager routing, and actionable API/worker/database/backup alerts.
3. Run representative load, soak, chaos, failover, and graceful-shutdown tests against staging; define and verify SLOs and error budgets.
4. Commission an independent penetration test and remediate all critical/high findings.
5. Obtain explicit sign-off from security, operations, and service ownership.

**Evidence required:** test reports, alert delivery proof, on-call ownership, SLO/RPO/RTO approval, penetration-test remediation, and signed release decision. No customer data before all five stages pass.

## Local preflight

```sh
./ops/preflight.sh
```

Preflight is read-only. It checks local prerequisites and static contracts; it does not run PostgreSQL integration, Docker runtime, a real restore, load testing, or penetration testing. A passing preflight is not production approval.
