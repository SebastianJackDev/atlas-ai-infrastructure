# Atlas AI Infrastructure — Hosting and deployment plan

**Current status: staging/production deployment is not configured. This document is a deployment plan, not evidence of a live deployment or production approval.**

## Recommended hosting approach

Keep GitHub as the source of truth for code, pull requests, CI, and Docker image builds. Run the API and worker on a Docker-capable Linux VPS for an always-on staging environment. Do not use GitHub Pages for the backend.

A small VPS is generally more suitable than a free application-hosting tier for this project's always-running API + background worker + persistent database requirements. Render's free web services sleep after 15 minutes of inactivity, free services cannot attach persistent disks, free background workers are unavailable, and free Postgres expires after 30 days. Therefore, Render Free is for a disposable demo only, not Atlas production or durable staging.

## Hosting choices

1. **Lowest-cost always-on VPS (recommended for staging):** provision a Linux x86_64 VPS with at least 2 vCPU and 4 GB RAM, Docker Engine, Docker Compose v2, firewall, and TLS reverse proxy. Hetzner is one candidate; confirm the current region, price, tax, and account requirements in its dashboard before ordering. This is paid infrastructure and requires the owner's explicit purchase approval.
2. **Render Free (demo only):** useful for testing a single API endpoint, but it cannot host the complete Atlas stack with a persistent worker and durable free PostgreSQL. Do not put customer data or production credentials there.
3. **Render paid services:** possible, but the API, worker, persistent storage, and PostgreSQL are separately billed. Confirm the full monthly estimate before creating services.

## Required topology

- GitHub repository: source control and CI.
- Linux VPS: Docker API, worker, and TLS reverse proxy for staging.
- PostgreSQL 16: private network only; use dedicated per-tenant API and worker database principals, verified TLS, and encrypted backups.
- Identity provider: OIDC issuer, audience, and JWKS endpoint. Production mode must not use development API keys.
- Secrets: deliver through the host's secret mechanism or root-owned files with restrictive permissions. Never commit secrets or paste them into issues/chat.

The current `docker-compose.production.yml` expects an externally managed PostgreSQL service and file-mounted secrets. It binds the API to loopback, so a TLS reverse proxy must be configured separately. The API and worker each need their own tenant-scoped database credentials and secret mounts.

## Deployment blockers that must be resolved first

- The release gate currently says **NOT APPROVED FOR PRODUCTION**.
- Confirm and commit `control-plane/package-lock.json` and `worker/go.sum`; the release gate requires reproducible dependency installs.
- Run the exact CI workflow on the final commit and retain successful results.
- Provision PostgreSQL 16, apply migrations on a clean database, and execute RLS and two-tenant principal-isolation tests against that database.
- Configure a real OIDC provider and verify tenant membership, permissions, key rotation, and revocation.
- Configure TLS, secret delivery, firewall rules, monitoring/alert routing, and encrypted backup retention.
- Perform an actual backup restore drill, then load/soak/failover and independent security testing.

## Safe rollout sequence

1. Provision a non-production VPS only after explicit cost approval.
2. Install and harden Docker/Compose, SSH access, firewall, and TLS ingress.
3. Provision isolated staging PostgreSQL and OIDC; do not reuse customer credentials.
4. Supply secrets out-of-band using root-owned files; verify file permissions and CA trust.
5. Run database migrations and tenant-isolation tests before starting API/worker.
6. Deploy the API and worker; verify `/health/ready`, authenticated task creation/readback, worker processing, and metrics access.
7. Verify logs, alerts, backups, and a restore drill.
8. Keep the environment marked **staging** until every release-gate item has retained evidence and been reviewed.

## Owner actions required

- Create/verify the hosting-provider account and approve the exact monthly spend.
- Select the server region and approve whether PostgreSQL is hosted on a separate managed service or isolated on the VPS for staging only.
- Provide OIDC provider configuration and tenant-scoped database credentials through the provider's secret manager or secure file upload—not in GitHub source code or chat.

**Do not connect real customer data or expose the service as production until the release gate is formally approved.**
