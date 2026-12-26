# Production-readiness scorecard (100 points)

A score is awarded only for evidence from the target deployment. Source-code presence or a passing unit test alone does not satisfy a production gate. Any failed critical security gate blocks production launch regardless of the numeric score.

| Domain | Points | Evidence required |
|---|---:|---|
| Tenant isolation and authorization | 20 | Negative cross-tenant API and direct-RLS tests; compromised-process threat review; tenant lifecycle controls |
| Authentication and secrets | 10 | OIDC/JWT or approved identity, key rotation/revocation, secret manager, audited access |
| Data and transaction integrity | 15 | Migration strategy, idempotency, atomic task/audit transitions, concurrency and fencing tests |
| Reliability and recovery | 15 | Backup/restore drills, measured RPO/RTO, failure injection, worker crash/reclaim tests |
| Performance and capacity | 10 | Reproducible load/soak tests, queue limits, per-tenant quotas/fairness, capacity model |
| Observability and operations | 10 | SLOs, dashboards, alerts, tracing, runbooks, on-call ownership, incident exercises |
| Supply-chain and application security | 10 | Lockfiles, dependency/container scans, SBOM, secret scanning, independent penetration test |
| Deployment and network security | 10 | TLS, network policies, hardened images, least privilege, controlled rollout/rollback |
| **Total** | **100** | **All critical gates must pass** |

## Current evidence status

- Implemented in source: tenant-key-to-tenant mapping, API/worker database role separation, forced RLS with a new `session_user` tenant-principal policy for dedicated production tenant logins (migration 004; not yet executed here), protected metrics, request/rate/DB limits, loopback-only Compose API publishing, non-root/read-only service containers, lease fencing/heartbeat, and transactional worker start/outcome audit events, tenant-scoped 24-hour API idempotency, active-task quotas with per-tenant serialization, bounded worker concurrency.
- Static checks performed in the editing environment: JSON/YAML parsing, toolchain declaration checks, Compose exposure/read-only assertions, quota and migration wiring checks, RLS-policy presence, and `gofmt` formatting.
- Not verified here: TypeScript build/tests, Go tests/race/vet, PostgreSQL schema and RLS execution, API-to-PostgreSQL integration, Docker image builds, Compose startup, vulnerability scans, load/soak, backup restore, chaos, or penetration tests.
- Known remaining production work: managed identity and tenant provisioning/key rotation; execution and independent review of the new `session_user` per-tenant database principal model; migration orchestration; transactional outbox for external side effects (API admission idempotency is present); TLS ingress and database TLS policy; backup/restore and retention/deletion; fair scheduling across tenants; tracing/SLOs/alerts; independent security review.

**Current score: NOT CERTIFIED.** Do not convert this checklist into a numeric production score until the evidence above has been collected. A score of 100/100 requires every row to be independently evidenced and all critical gates to pass.
