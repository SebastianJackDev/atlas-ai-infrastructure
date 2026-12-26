# ADR 0003: Per-tenant authenticated PostgreSQL principals

- Status: Implemented as a production candidate; PostgreSQL execution and independent review remain OPEN.
- Decision date: 2026-12-21

## Context

The original shared `atlas_api` login relied on the mutable `app.tenant_id` custom GUC. A compromised API process holding that credential could set the GUC to another tenant. The shared global `atlas_worker` role also had cross-tenant queue access.

## Decision

Production uses separate API and worker deployments per tenant:

- API login: `atlas_tenant_<tenant-id>`.
- Worker login: `atlas_worker_<tenant-id>`.
- Tenant IDs are limited to 50 safe ASCII characters so the PostgreSQL role name stays within PostgreSQL's 63-byte identifier limit.
- Each process receives only its own tenant's database credential. Neither process receives database-owner, superuser, other-tenant, or global worker credentials.
- RLS policies derive tenant identity from PostgreSQL `session_user`, not from `app.tenant_id`. Changing a GUC cannot switch tenant identity.
- Compose passes one `TENANT_ID` to both services. The API checks `ATLAS_DATABASE_TENANT_ID` against `atlas_tenant_<id>` and rejects OIDC identities whose tenant claim differs.
- The Go worker checks `WORKER_TENANT_ID` against `atlas_worker_<id>` and retains verified PostgreSQL TLS requirements.
- PostgreSQL tenant IDs are limited to 50 safe ASCII characters so the prefixed login names remain within the 63-byte PostgreSQL role-name limit.
- Dedicated role provisioning rejects unsafe IDs/passwords, unexpected role memberships, and database-object ownership. API and worker role templates have separate grants.
- Composite `(tenant_id, task_id)` foreign key prevents idempotency records from referencing another tenant's task.

The legacy shared `atlas_api` and `atlas_worker` roles remain for local integration/development compatibility only. They are not valid production credentials. The SQL isolation test includes a development-only negative control proving that `atlas_api` can spoof `app.tenant_id`; the production acceptance section separately tests the non-spoofable `session_user` tenant principals.

## Required acceptance tests

1. On PostgreSQL 16, prove tenant A API login cannot read, insert, update, or delete tenant B rows even after setting `app.tenant_id` to tenant B.
2. Prove tenant A worker login can claim/update tenant A tasks but cannot see or update tenant B tasks.
3. Prove neither tenant A login is a member of tenant B roles, global worker roles, owner roles, or roles with `BYPASSRLS`.
4. Verify production API rejects an OIDC token for a different tenant and rejects a shared/global database login at startup.
5. Verify production worker rejects a missing/mismatched tenant ID or global worker login.
6. Test credential rotation/revocation, pool reconnects, migration rollback, and backup/restore.
7. Run independent review against API-process and worker-process compromise assumptions.

## Consequences

The production boundary is now deployment and credential isolation, not a shared in-process tenant credential map. A compromised API or worker should be limited to one tenant if orchestration does not mount other credentials and the role graph remains constrained. The database-owner plane and schema owner remain trusted. This is a candidate design only until the acceptance tests pass against a real PostgreSQL deployment.
