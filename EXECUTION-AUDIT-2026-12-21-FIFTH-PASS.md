# Atlas AI Infrastructure — fifth execution pass

Date: 2026-12-21
Candidate: v0.4.9 restore-safety hardening candidate

## Decision

**NOT APPROVED FOR PRODUCTION.** This pass adds fail-closed restore target verification and archive validation. It does not substitute for a real PostgreSQL/age recovery drill or the blocked build, container, tenant-isolation, and independent assurance gates.

## Changes made

- `ops/restore-drill.sh` now requires `RESTORE_EXPECTED_DATABASE` and compares it with PostgreSQL `current_database()` before decrypting or restoring.
- The decrypted custom-format archive is checked with `pg_restore --list` before the destructive `pg_restore --clean` invocation.
- `ops/tests/backup-restore-safety.sh` now verifies rejection of unexpected database names and unreadable archives, in addition to isolation confirmation and checksum mismatch.
- Updated restore documentation and release metadata to v0.4.9.

## Checks executed in this pass

- `sh -n ops/restore-drill.sh ops/tests/backup-restore-safety.sh` — PASS.
- `sh ops/tests/backup-restore-safety.sh` — PASS (stub executables only; not a real PostgreSQL or age test).

## Remaining release blockers

1. PostgreSQL 16+: run migrations and two-tenant API/worker RLS compromise tests; retain raw logs.
2. Connected build runner: generate genuine `control-plane/package-lock.json` and `worker/go.sum`; run npm and Go test/build/security suites.
3. Docker/Compose: build and run images, validate health, shutdown, secrets, TLS, and resource limits.
4. Real backup recovery: use real `pg_dump`, `pg_restore`, `psql`, and `age`; verify application-level data, retention, offsite copy, and measured RPO/RTO.
5. Staging assurance: real IdP/JWKS lifecycle tests, dependency/image/secret scans, SBOM, alert routing, load/soak/chaos/failover, and independent penetration testing.

No customer data or public traffic is authorized.
