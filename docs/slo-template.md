# Production SLO and operational ownership template

**Status: NOT APPROVED — values and owners must be completed by the service and data owners.**

| Item | Required decision | Owner / evidence |
|---|---|---|
| Service owner | Named team and escalation contact | TBD |
| API availability SLO | Target, rolling window, exclusions, and probe definition | TBD |
| API admission latency | p50/p95/p99 target and load profile | TBD |
| Admission success rate | Eligible-request denominator and target | TBD |
| Queue wait time | p50/p95/p99 target by tenant and task class | TBD |
| Task completion/failure | Success target, retry policy, poison-task policy | TBD |
| Tenant fairness | Maximum queue share, active-task quota, starvation threshold | TBD |
| Error budget | Budget policy, freeze criteria, review cadence | TBD |
| RPO | Approved maximum data-loss window | TBD |
| RTO | Approved recovery-time objective | TBD |
| Backup freshness | Schedule, encryption key owner, alert threshold | TBD |
| Restore verification | Frequency, isolated target, evidence retention | TBD |
| Incident response | Primary/secondary on-call and severity matrix | TBD |
| Alert delivery | Alertmanager receiver, paging route, test evidence | TBD |
| Tracing | OpenTelemetry SDK/exporter, sampling, retention, redaction | TBD |
| Dashboards | API, worker, PostgreSQL, tenant fairness, backup health | TBD |

## Minimum launch evidence

- SLOs approved by the service owner and data owner.
- Dashboards and alerts validated with a test incident; Alertmanager delivery evidence retained.
- Distributed traces verified end-to-end with sensitive payloads and credentials redacted.
- RPO/RTO measured in a restore/failover exercise, not inferred from configuration.
- On-call escalation and rollback exercised in staging.
