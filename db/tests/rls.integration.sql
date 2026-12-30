-- Integration assertions for tenant isolation and worker access.
\set ON_ERROR_STOP on
BEGIN;

INSERT INTO tasks (id, tenant_id, kind, input, status, max_attempts)
VALUES
 ('11111111-1111-4111-8111-111111111111', 'tenant-a', 'echo', '{}'::jsonb, 'queued', 3),
 ('22222222-2222-4222-8222-222222222222', 'tenant-b', 'echo', '{}'::jsonb, 'queued', 3);

SET LOCAL ROLE atlas_api;
SELECT set_config('app.tenant_id', 'tenant-a', true);

DO $$
DECLARE visible_count integer;
BEGIN
  SELECT count(*) INTO visible_count FROM tasks;
  IF visible_count <> 1 THEN
    RAISE EXCEPTION 'RLS isolation failed: tenant-a can see % tasks, expected 1', visible_count;
  END IF;
  SELECT count(*) INTO visible_count FROM idempotency_keys;
  IF visible_count <> 0 THEN
    RAISE EXCEPTION 'RLS isolation failed: unexpected idempotency rows visible';
  END IF;
  SELECT count(*) INTO visible_count FROM audit_events;
  IF visible_count <> 0 THEN
    RAISE EXCEPTION 'RLS isolation failed: unexpected audit rows visible';
  END IF;
END $$;

DO $$
BEGIN
  BEGIN
    INSERT INTO tasks (tenant_id, kind, input, status, max_attempts)
    VALUES ('tenant-b', 'echo', '{}'::jsonb, 'queued', 3);
    RAISE EXCEPTION 'RLS write isolation failed: cross-tenant insert was accepted';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;

RESET ROLE;
SET LOCAL ROLE atlas_worker;
DO $$
DECLARE visible_count integer;
BEGIN
  SELECT count(*) INTO visible_count FROM tasks;
  IF visible_count <> 2 THEN
    RAISE EXCEPTION 'Worker access failed: expected 2 tasks, got %', visible_count;
  END IF;
END $$;
INSERT INTO audit_events (tenant_id, aggregate_id, event_type, actor, payload)
VALUES ('tenant-a', '11111111-1111-4111-8111-111111111111', 'task.started', 'ci-worker', '{}'::jsonb);

ROLLBACK;
