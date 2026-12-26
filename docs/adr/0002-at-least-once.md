# ADR 0002: At-least-once execution

- Status: Accepted
- Decision: tasks with expired leases can be reclaimed and retried up to a bounded attempt count.
- Rationale: process crashes can occur after side effects but before acknowledgement.
- Consequence: the platform cannot promise exactly-once external effects. Integrations must use idempotency keys, transactional outbox/inbox, or deduplication.
