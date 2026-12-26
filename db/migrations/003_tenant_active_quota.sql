-- Apply once to existing databases as the database owner. Safe to rerun.
CREATE INDEX IF NOT EXISTS tasks_tenant_active_idx ON tasks(tenant_id) WHERE status IN ('queued','running');
