# Threat model (hardened candidate; not an audit)

## Assets
Tenant task inputs/outputs, API credentials, audit history, database availability, worker leases and service secrets.

## Trust boundaries
External API clients -> OIDC-aware per-tenant control plane -> tenant-scoped PostgreSQL principal; tenant-scoped worker -> tenant-scoped PostgreSQL principal; deployment environment/secrets store -> services; database-owner plane -> schema and role provisioning.

## Threats and current mitigations
- Cross-tenant object access: production API validates RS256 OIDC tokens, issuer, audience, time claims, tenant claim and task permissions. Each API instance has one fixed tenant ID and a database login named `atlas_tenant_<tenant>`. PostgreSQL RLS derives tenant identity from `session_user`, so changing `app.tenant_id` cannot switch tenants. Caller-supplied tenant headers are ignored.
- Worker compromise: production workers are also single-tenant and authenticate as `atlas_worker_<tenant>`. Their RLS policies expose only that tenant's tasks. The legacy global `atlas_worker` role remains for development/integration only and must never be used in production.
- Database privilege escalation: tenant API and worker roles are non-superuser, non-creator, `NOBYPASSRLS`, and provisioning rejects unexpected role memberships and database-object ownership. The schema/database owner remains trusted. Actual PostgreSQL role graph and compromise tests are still pending.
- Credential theft: static tenant API keys are development-only. Production uses OIDC RS256 tokens against JWKS. IdP MFA, tenant membership lifecycle, permission revocation, signing-key rotation drills, managed secret storage and administrative audit still require deployment configuration.
- RLS bypass by compromised service: a compromised API or worker should be limited to the one tenant associated with its authenticated PostgreSQL login, provided orchestration mounts no other tenant credentials and the role graph is constrained. The old shared `atlas_api`/`app.tenant_id` and global `atlas_worker` paths are development-only and are not production boundaries.
- Task replay / duplicate side effects: execution is at-least-once. Fencing protects completion ownership, and API admission uses tenant-scoped idempotency. External side effects still require idempotency keys/outbox/inbox patterns.
- Resource exhaustion: API rate and payload limits plus DB timeouts are configured. Per-tenant active-task quotas and worker concurrency controls exist; queue-depth limits, fair scheduling and load testing remain required.
- Malicious task payload: task kind is allowlisted to `echo`; every future handler needs strict validation, resource limits and sandboxing before accepting untrusted workloads.
- Database transport: API production mode requires a CA file and certificate validation; worker production mode requires verified TLS. The bundled Compose PostgreSQL service is not TLS-configured and is not a production database topology.
- Data exposure/availability: TLS ingress, encrypted backups, restore drills, retention/deletion workflows, WAF/network policy, tracing, alerting and compliance controls remain deployment requirements.

## Explicit non-goals
This document is not a security audit, penetration test, compliance attestation, or proof of production readiness. The database isolation migration and compromise tests must run against PostgreSQL 16 before production approval.
