# Google Cloud Run staging deployment

**Status: deployment template only. No Google Cloud resources have been created and no service is live. This is not production approval.**

This repository can deploy the TypeScript API as a Cloud Run service. The workflow is deliberately manual and targets the GitHub environment `google-cloud-staging`. It uses GitHub Actions Workload Identity Federation; do not create or commit a service-account JSON key.

## Important architecture decisions

- The API is a stateless HTTP service and is a suitable Cloud Run Service workload.
- Each API deployment serves exactly one tenant. The database login must be `atlas_tenant_<tenant-id>`; the OIDC tenant claim must match.
- PostgreSQL must be hosted separately and reachable over verified TLS. The API database URL secret must include `sslmode=verify-full` and `sslrootcert=/var/secrets/postgres-ca`.
- The worker in this repository is a long-running database-polling process. It is **not** deployed by this API workflow. A Cloud Run Job is for finite work that exits; a Worker Pool is intended for always-on queue consumers. Worker Pool cost and operational behavior must be evaluated separately before selecting it. Do not assume the API free tier covers a continuously running worker.
- Cloud Run instances have disposable local filesystems. Do not store database state, uploads, or backups on the container filesystem.

## Current blockers

1. `control-plane/package-lock.json` is absent. The workflow fails closed until a reviewed lockfile is committed.
2. `worker/go.sum` is absent. Worker builds are not yet reproducible.
3. The production release gate remains **NOT APPROVED FOR PRODUCTION**. PostgreSQL 16 tenant-isolation tests, real OIDC lifecycle, clean migrations, actual encrypted backup/restore, load/soak/failover, monitoring, and independent security testing remain required.
4. No Google Cloud project, billing account, Artifact Registry repository, Workload Identity Federation provider, service account, Secret Manager secrets, or database have been configured by this repository change.

## One-time Google Cloud setup

Create a Google Cloud project and configure billing only if you explicitly accept the possibility of charges. Enable:

- Cloud Run API
- Artifact Registry API
- IAM Credentials API
- Security Token Service API
- Secret Manager API

Create an Artifact Registry Docker repository named `atlas` in the chosen region.

Configure Workload Identity Federation for GitHub Actions, restricted to this repository and the `main` branch. Grant the deploy service account only the permissions needed to push to the `atlas` Artifact Registry repository, deploy/update the Cloud Run service, act as its runtime service account, and access the three named Secret Manager secrets. Avoid project-wide Editor/Owner roles.

Create the GitHub Actions environment `google-cloud-staging` and configure:

### Environment variables

- `ATLAS_OIDC_ISSUER`
- `ATLAS_OIDC_AUDIENCE`
- `ATLAS_OIDC_JWKS_URL`

### Environment secrets

- `GCP_WORKLOAD_IDENTITY_PROVIDER`
- `GCP_DEPLOY_SERVICE_ACCOUNT`
- `ATLAS_API_DATABASE_URL_SECRET` — Secret Manager secret name, not its value
- `ATLAS_METRICS_TOKEN_SECRET` — Secret Manager secret name, not its value
- `ATLAS_POSTGRES_CA_SECRET` — Secret Manager secret name, not its value

The three Secret Manager secrets must contain the API tenant-scoped PostgreSQL URL, a random metrics bearer token of at least 32 characters, and the trusted PostgreSQL CA certificate respectively. Never place secret values in GitHub variables, source files, workflow inputs, or chat. Grant the Cloud Run runtime service identity Secret Manager Secret Accessor on only these secrets.

## Deploy

After the lockfile and cloud identity prerequisites are complete:

1. Open GitHub Actions.
2. Select **Deploy Atlas API to Google Cloud Run**.
3. Select **Run workflow** on `main`.
4. Enter the project ID, region, and fixed tenant ID.
5. Run only against a non-production staging database and identity provider.

The workflow caps the API at one instance, uses request-based CPU throttling, and sets a small database pool. These are cost-control defaults, not capacity or production guarantees. The service is publicly reachable at the Cloud Run URL, but application routes still require the configured OIDC bearer token; health endpoints are intentionally public.

## Cost and cleanup

Cloud Run has a monthly always-free allowance, but it requires an active Cloud Billing account and overages are billable. The current published allowance for request-based billing is 2 million requests, 180,000 vCPU-seconds, 360,000 GiB-seconds, and 1 GB outbound transfer from North America. Other products (Artifact Registry storage, database hosting, networking, logs, secrets, worker compute) can incur separate charges. Configure budget alerts; they do not stop spending automatically.

For a strict no-surprise-cost test, do not create paid database or worker resources. Delete the Cloud Run service and Artifact Registry images/repository when finished, and verify that no billable resources remain.

## Official references

- Cloud Run deployment: https://docs.cloud.google.com/run/docs/deploying
- Cloud Run workload types: https://docs.cloud.google.com/run/docs/overview/what-is-cloud-run
- Cloud Run free tier and billing requirement: https://docs.cloud.google.com/free/docs/free-cloud-features
- GitHub Actions authentication with Workload Identity Federation: https://github.com/google-github-actions/auth
