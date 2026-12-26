# Operations runbook (local reference)

## Readiness
- `GET /health/live`: process liveness.
- `GET /health/ready`: database connectivity.
- `GET /metrics`: Prometheus metrics; authenticate with the dedicated bearer token. Prometheus must mount the token at `/etc/prometheus/atlas-metrics-token`.

## Common incidents
### Queue backlog grows
1. Check API admission rate and worker logs.
2. Check PostgreSQL CPU, connections, locks, and disk.
3. Add workers only after checking database capacity.
4. Inspect oldest queued task age and poison-task rate.

### Tasks remain running
1. Check worker health and database connectivity.
2. Wait for lease expiry; another worker can reclaim the task.
3. Verify the handler is idempotent before manually replaying work.

### Database unavailable
1. Stop admission or return 503 at the edge.
2. Restore PostgreSQL using the approved backup procedure.
3. Verify readiness and task counts before reopening traffic.

## Alerts and SLO ownership

Prometheus loads `deploy/alerts.yml` for API scrape availability and authentication-failure spikes. Configure an Alertmanager receiver, paging policy, and escalation owner in the deployment environment; the repository does not configure a destination or prove alert delivery. Worker queue-age, task failure, database saturation, backup freshness, and restore-failure alerts still require worker/DB/backup metrics and are release blockers.

Before launch, complete and approve [`docs/slo-template.md`](slo-template.md). The service owner must approve measurable SLOs and error budgets for API availability, task admission latency/success, queue wait, and task completion. Record target values, measurement windows, exclusions, and paging thresholds in the service's operational SLO document. Set RTO/RPO and backup schedules with the data owner; do not use unapproved example values.


## Idempotency record retention
The API retains idempotency keys for 24 hours. Configure a controlled database-owner maintenance job to remove expired records, for example:

```sql
DELETE FROM idempotency_keys WHERE expires_at < now();
```

Do not grant the API or worker role permission to delete audit or idempotency records as a shortcut for maintenance.


## Production secret files

The production Compose template reads file paths from `.env.production` and mounts these as read-only secrets: `api_database_url`, `worker_database_url`, `metrics_token`, and `postgres_ca`. The API DSN file must authenticate as `atlas_tenant_<TENANT_ID>` and must not include `sslmode`, `sslrootcert`, `sslcert`, or `sslkey` query parameters; the API loads its trusted CA from `DATABASE_SSL_CA` and passes explicit certificate verification options to node-postgres. The worker DSN file must authenticate as `atlas_worker_<TENANT_ID>` and include `sslmode=verify-full&sslrootcert=/run/secrets/postgres_ca`. Keep these files in a secret manager or a protected deployment directory, set restrictive host permissions, and never commit the `secrets/` directory.
