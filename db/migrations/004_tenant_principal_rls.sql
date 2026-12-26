-- Production tenant isolation: bind rows to the authenticated PostgreSQL login role.
-- API instances must use exactly one dedicated login: atlas_tenant_<tenant_id>.
-- session_user cannot be changed by SET ROLE or by setting app.tenant_id.
-- Apply as the schema owner; safe to rerun.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'atlas_tenant_template') THEN
    CREATE ROLE atlas_tenant_template NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS NOREPLICATION;
  END IF;
END $$;
ALTER ROLE atlas_tenant_template NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS NOREPLICATION;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'atlas_worker_tenant_template') THEN
    CREATE ROLE atlas_worker_tenant_template NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS NOREPLICATION;
  END IF;
END $$;
ALTER ROLE atlas_worker_tenant_template NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS NOREPLICATION;

REVOKE CREATE ON SCHEMA public FROM PUBLIC;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_auth_members m
    JOIN pg_roles r ON r.oid = m.member
    WHERE r.rolname IN ('atlas_tenant_template', 'atlas_worker_tenant_template')
  ) THEN
    RAISE EXCEPTION 'Atlas tenant privilege templates must not inherit from any other database roles';
  END IF;
END $$;

ALTER TABLE tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE tasks FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tasks_authenticated_principal ON tasks;
CREATE POLICY tasks_authenticated_principal ON tasks
  FOR ALL TO PUBLIC
  USING (tenant_id = CASE
    WHEN left(session_user::text, length('atlas_tenant_')) = 'atlas_tenant_' THEN substring(session_user FROM '^atlas_tenant_(.+)$')
    WHEN left(session_user::text, length('atlas_worker_')) = 'atlas_worker_' THEN substring(session_user FROM '^atlas_worker_(.+)$')
    ELSE NULL
  END)
  WITH CHECK (tenant_id = CASE
    WHEN left(session_user::text, length('atlas_tenant_')) = 'atlas_tenant_' THEN substring(session_user FROM '^atlas_tenant_(.+)$')
    WHEN left(session_user::text, length('atlas_worker_')) = 'atlas_worker_' THEN substring(session_user FROM '^atlas_worker_(.+)$')
    ELSE NULL
  END);

ALTER TABLE idempotency_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE idempotency_keys FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS idempotency_authenticated_principal ON idempotency_keys;
CREATE POLICY idempotency_authenticated_principal ON idempotency_keys
  FOR ALL TO PUBLIC
  USING (tenant_id = CASE
    WHEN left(session_user::text, length('atlas_tenant_')) = 'atlas_tenant_' THEN substring(session_user FROM '^atlas_tenant_(.+)$')
    WHEN left(session_user::text, length('atlas_worker_')) = 'atlas_worker_' THEN substring(session_user FROM '^atlas_worker_(.+)$')
    ELSE NULL
  END)
  WITH CHECK (tenant_id = CASE
    WHEN left(session_user::text, length('atlas_tenant_')) = 'atlas_tenant_' THEN substring(session_user FROM '^atlas_tenant_(.+)$')
    WHEN left(session_user::text, length('atlas_worker_')) = 'atlas_worker_' THEN substring(session_user FROM '^atlas_worker_(.+)$')
    ELSE NULL
  END);

ALTER TABLE audit_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_events FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS audit_authenticated_principal ON audit_events;
CREATE POLICY audit_authenticated_principal ON audit_events
  FOR ALL TO PUBLIC
  USING (tenant_id = CASE
    WHEN left(session_user::text, length('atlas_tenant_')) = 'atlas_tenant_' THEN substring(session_user FROM '^atlas_tenant_(.+)$')
    WHEN left(session_user::text, length('atlas_worker_')) = 'atlas_worker_' THEN substring(session_user FROM '^atlas_worker_(.+)$')
    ELSE NULL
  END)
  WITH CHECK (tenant_id = CASE
    WHEN left(session_user::text, length('atlas_tenant_')) = 'atlas_tenant_' THEN substring(session_user FROM '^atlas_tenant_(.+)$')
    WHEN left(session_user::text, length('atlas_worker_')) = 'atlas_worker_' THEN substring(session_user FROM '^atlas_worker_(.+)$')
    ELSE NULL
  END);

GRANT USAGE ON SCHEMA public TO atlas_tenant_template;
GRANT SELECT ON tasks TO atlas_tenant_template;
GRANT INSERT (tenant_id, kind, input, status, max_attempts) ON tasks TO atlas_tenant_template;
GRANT INSERT (tenant_id, aggregate_id, event_type, actor, payload) ON audit_events TO atlas_tenant_template;
GRANT USAGE, SELECT ON SEQUENCE audit_events_id_seq TO atlas_tenant_template;
GRANT SELECT ON idempotency_keys TO atlas_tenant_template;
GRANT INSERT (tenant_id, key, request_hash, expires_at) ON idempotency_keys TO atlas_tenant_template;
GRANT UPDATE (request_hash, task_id, created_at, expires_at) ON idempotency_keys TO atlas_tenant_template;

-- Prevent cross-tenant foreign-key references even if a compromised API submits arbitrary SQL.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'tasks_tenant_id_id_unique'
      AND conrelid = 'tasks'::regclass
  ) THEN
    ALTER TABLE tasks ADD CONSTRAINT tasks_tenant_id_id_unique UNIQUE (tenant_id, id);
  END IF;
END $$;

ALTER TABLE idempotency_keys DROP CONSTRAINT IF EXISTS idempotency_keys_task_id_fkey;
ALTER TABLE idempotency_keys DROP CONSTRAINT IF EXISTS idempotency_keys_tenant_task_fkey;
ALTER TABLE idempotency_keys
  ADD CONSTRAINT idempotency_keys_tenant_task_fkey
  FOREIGN KEY (tenant_id, task_id) REFERENCES tasks(tenant_id, id)
  ON DELETE SET NULL (task_id);



-- Workers are also deployed per tenant; no production worker receives global queue access.
GRANT USAGE ON SCHEMA public TO atlas_worker_tenant_template;
GRANT SELECT ON tasks TO atlas_worker_tenant_template;
GRANT UPDATE (status, attempts, available_at, lease_owner, lease_expires_at, lease_generation, output, last_error, updated_at) ON tasks TO atlas_worker_tenant_template;
GRANT INSERT (tenant_id, aggregate_id, event_type, actor, payload) ON audit_events TO atlas_worker_tenant_template;
GRANT USAGE, SELECT ON SEQUENCE audit_events_id_seq TO atlas_worker_tenant_template;
