# ADR 0001: PostgreSQL-backed durable task queue

- Status: Accepted for reference implementation
- Context: task admission and worker ownership must survive process restarts.
- Decision: PostgreSQL is the source of truth. Workers claim with `FOR UPDATE SKIP LOCKED`; lease generation fences stale acknowledgements.
- Consequences: simple operational footprint and transactional audit. Throughput is bounded by database capacity; partitioning or a dedicated broker may be needed at higher scale. Execution is at-least-once, so handlers need idempotency.
