# Oracle Cloud Always Free deployment runbook

**Status: preparation only. No OCI tenancy, VM, network, DNS, secrets, database, or deployment has been created by this document. This is a staging plan, not production approval.**

## Target and cost boundary

Target OCI Always Free resources in the tenancy's **home region** only:

- OCI Ampere A1 Flex: maximum combined allowance of 2 OCPUs and 12 GB RAM per month (1,500 OCPU-hours and 9,000 GB-hours).
- Up to 200 GB total Always Free Block Volume, including boot volumes.
- Up to 20 GB Object Storage in an Always Free-only tenancy.
- Always Free capacity can be unavailable in the selected home region. Do not substitute a paid shape or resource to work around capacity errors.
- Oracle may reclaim idle Always Free compute instances. Current policy defines idle using a seven-day window with CPU, network, and (for A1) memory utilization below 20% at the 95th percentile.

Official references:
- https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm
- https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier.htm
- https://www.oracle.com/cloud/free/faq/

**Cost guardrail:** Do not upgrade to Pay As You Go, create paid resources, or exceed Always Free quotas without explicit owner approval. During sign-up Oracle may require a payment card for identity verification. Never place card details, passwords, private keys, database URLs, OIDC secrets, or tokens in this repository or chat.

## Proposed first deployment: isolated staging

Use one Ubuntu ARM64 A1 VM for a disposable staging environment only:

- Docker Engine and Docker Compose v2.
- Atlas API and worker containers built for linux/arm64.
- PostgreSQL 16 on the same VM, on a private Docker network only; no public PostgreSQL port.
- Host firewall: allow SSH only from the owner's trusted IP and HTTPS (443) only; do not expose 5432, 8080, or metrics publicly.
- TLS reverse proxy in front of the API. Keep the API bound to loopback behind the proxy.
- Root-owned secret files with restrictive permissions; tenant-scoped API and worker DB credentials must be distinct.
- Encrypted backups copied off the VM to a separate protected destination, then a real isolated restore drill.

This single-VM topology has a single point of failure and does not provide high availability. It is suitable only for a non-customer staging exercise. Do not put customer data or production credentials on it.

## Compatibility and known blockers

1. The existing `docker-compose.production.yml` expects an externally managed PostgreSQL endpoint and file-mounted secrets; it does not include a PostgreSQL service.
2. The API and worker production configuration require a fixed tenant ID, dedicated matching PostgreSQL logins, verified PostgreSQL TLS, and real OIDC issuer/audience/JWKS settings.
3. `control-plane/package-lock.json` and `worker/go.sum` must be generated, reviewed, committed, and consumed with deterministic `npm ci` and `go mod download`. Do not generate them implicitly inside production image builds.
4. Run all migrations on a clean PostgreSQL 16 database, including `db/migrations/004_tenant_principal_rls.sql`, and execute the two-tenant RLS/principal-isolation tests.
5. The existing production release gate is **NOT APPROVED FOR PRODUCTION**. Keep it that way until every mandatory gate has evidence.

## Safe implementation sequence

1. Owner creates an OCI Free Tier account and records the home region. Confirm the console labels every selected resource **Always Free**.
2. Owner provisions only an A1 Flex VM within the combined 2 OCPU / 12 GB allowance, using Ubuntu ARM64. If capacity is unavailable, stop and wait; do not select paid capacity.
3. Harden SSH, firewall, updates, Docker permissions, and disk layout. Do not open the Docker daemon remotely.
4. Build and test both images for linux/arm64 in CI. Confirm runtime dependencies and native binaries are ARM-compatible.
5. Design and review a staging-only Compose overlay that adds PostgreSQL privately and provides PostgreSQL TLS with hostname verification. Do not deploy until the exact configuration and migration path have been tested in CI.
6. Configure an OIDC test tenant and separate API/worker PostgreSQL principals. Deliver all secrets out-of-band.
7. Deploy staging; verify readiness, authenticated task creation/readback, worker execution, tenant isolation, logs, and metrics.
8. Configure encrypted backups and retention; perform an actual restore to a separate isolated database and verify restored application data.
9. Run load/soak, restart/failure, disk-capacity, and recovery tests. Record OCI usage and confirm it remains within Always Free limits.
10. Keep public traffic and customer data disabled until an independent release review approves every item in `PRODUCTION-RELEASE-GATE.md`.

## Owner-provided actions still required

- Create the OCI account and choose the home region.
- Provision the Always Free A1 VM in the OCI Console.
- Configure an OIDC test issuer and tenant.
- Provide secrets directly on the VM using a secure method; never commit or paste them into GitHub.
- Confirm a protected off-VM backup destination. The free Object Storage quota is limited and must be checked before relying on it.

## Current outcome

This runbook is a preparation artifact only. It does not prove OCI account eligibility, A1 capacity, a live VM, a working deployment, a real backup, or production readiness.
