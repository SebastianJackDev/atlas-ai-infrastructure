CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id text NOT NULL CHECK (tenant_id ~ '^[a-zA-Z0-9_-]{1,64}$'),
  kind text NOT NULL,
  input jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL CHECK (status IN ('queued','running','succeeded','failed')),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  max_attempts integer NOT NULL DEFAULT 3 CHECK (max_attempts BETWEEN 1 AND 20),
  available_at timestamptz NOT NULL DEFAULT now(),
  lease_owner text,
  lease_expires_at timestamptz,
  lease_generation bigint NOT NULL DEFAULT 0,
  output jsonb,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((status = 'running') OR (lease_owner IS NULL AND lease_expires_at IS NULL))
);
CREATE INDEX IF NOT EXISTS tasks_claim_idx ON tasks(status, available_at, created_at);
CREATE INDEX IF NOT EXISTS tasks_tenant_idx ON tasks(tenant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS tasks_tenant_active_idx ON tasks(tenant_id) WHERE status IN ('queued','running');

CREATE TABLE IF NOT EXISTS audit_events (
  id bigserial PRIMARY KEY,
  tenant_id text NOT NULL CHECK (tenant_id ~ '^[a-zA-Z0-9_-]{1,64}$'),
  aggregate_id uuid NOT NULL,
  event_type text NOT NULL,
  actor text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS audit_tenant_idx ON audit_events(tenant_id, created_at DESC);

-- Idempotency records prevent duplicate task admission on client retries.
CREATE TABLE IF NOT EXISTS idempotency_keys (
  tenant_id text NOT NULL CHECK (tenant_id ~ '^[a-zA-Z0-9_-]{1,64}$'),
  key text NOT NULL CHECK (length(key) BETWEEN 8 AND 128),
  request_hash char(64) NOT NULL,
  task_id uuid REFERENCES tasks(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  PRIMARY KEY (tenant_id, key)
);
CREATE INDEX IF NOT EXISTS idempotency_expiry_idx ON idempotency_keys(expires_at);

ALTER TABLE tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE tasks FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tasks_tenant_isolation ON tasks;
CREATE POLICY tasks_tenant_isolation ON tasks
  FOR ALL TO atlas_api
  USING (tenant_id = current_setting('app.tenant_id', true))
  WITH CHECK (tenant_id = current_setting('app.tenant_id', true));
DROP POLICY IF EXISTS tasks_worker_access ON tasks;
CREATE POLICY tasks_worker_access ON tasks
  FOR ALL TO atlas_worker USING (true) WITH CHECK (true);

ALTER TABLE idempotency_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE idempotency_keys FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS idempotency_tenant_isolation ON idempotency_keys;
CREATE POLICY idempotency_tenant_isolation ON idempotency_keys
  FOR ALL TO atlas_api
  USING (tenant_id = current_setting('app.tenant_id', true))
  WITH CHECK (tenant_id = current_setting('app.tenant_id', true));

ALTER TABLE audit_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_events FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS audit_tenant_isolation ON audit_events;
CREATE POLICY audit_tenant_isolation ON audit_events
  FOR ALL TO atlas_api
  USING (tenant_id = current_setting('app.tenant_id', true))
  WITH CHECK (tenant_id = current_setting('app.tenant_id', true));
DROP POLICY IF EXISTS audit_worker_access ON audit_events;
CREATE POLICY audit_worker_access ON audit_events
  FOR SELECT TO atlas_worker USING (true);
DROP POLICY IF EXISTS audit_worker_insert ON audit_events;
CREATE POLICY audit_worker_insert ON audit_events
  FOR INSERT TO atlas_worker WITH CHECK (true);

GRANT USAGE ON SCHEMA public TO atlas_api, atlas_worker;
GRANT SELECT, INSERT ON tasks TO atlas_api;
GRANT SELECT, INSERT ON audit_events TO atlas_api;
GRANT USAGE, SELECT ON SEQUENCE audit_events_id_seq TO atlas_api;
GRANT SELECT, INSERT, UPDATE ON idempotency_keys TO atlas_api;
GRANT SELECT, UPDATE ON tasks TO atlas_worker;
GRANT SELECT, INSERT ON audit_events TO atlas_worker;
GRANT USAGE, SELECT ON SEQUENCE audit_events_id_seq TO atlas_worker;
