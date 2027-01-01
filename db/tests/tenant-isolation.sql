\set ON_ERROR_STOP on
INSERT INTO tasks (id, tenant_id, kind, input, status) VALUES
  ('00000000-0000-0000-0000-00000000000a', 'tenant_a', 'echo', '{"message":"a"}', 'queued'),
  ('00000000-0000-0000-0000-00000000000b', 'tenant_b', 'echo', '{"message":"b"}', 'queued');

SET ROLE atlas_api;
BEGIN;
SELECT set_config('app.tenant_id', 'tenant_a', true);
DO $$
BEGIN
  IF (SELECT count(*) FROM tasks) <> 1 THEN
    RAISE EXCEPTION 'tenant isolation failed: API role can see another tenant';
  END IF;
  IF (SELECT count(*) FROM tasks WHERE tenant_id='tenant_b') <> 0 THEN
    RAISE EXCEPTION 'tenant isolation failed: explicit cross-tenant read succeeded';
  END IF;
  BEGIN
    INSERT INTO tasks (tenant_id, kind, input, status) VALUES ('tenant_b', 'echo', '{}', 'queued');
    RAISE EXCEPTION 'tenant isolation failed: cross-tenant insert unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;
COMMIT;
RESET ROLE;

SET ROLE atlas_worker;
DO $$
BEGIN
  IF (SELECT count(*) FROM tasks WHERE tenant_id IN ('tenant_a','tenant_b')) <> 2 THEN
    RAISE EXCEPTION 'worker access policy failed';
  END IF;
END $$;
RESET ROLE;

-- Idempotency records are tenant-scoped under the restricted API role.
SET ROLE atlas_api;
BEGIN;
SELECT set_config('app.tenant_id', 'tenant_a', true);
INSERT INTO idempotency_keys(tenant_id,key,request_hash,expires_at)
VALUES ('tenant_a','rls-test-key-001','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',now()+interval '1 day');
COMMIT;
BEGIN;
SELECT set_config('app.tenant_id', 'tenant_b', true);
DO $$
BEGIN
  IF (SELECT count(*) FROM idempotency_keys WHERE key='rls-test-key-001') <> 0 THEN
    RAISE EXCEPTION 'tenant isolation failed: tenant B can see tenant A idempotency record';
  END IF;
END $$;
ROLLBACK;
RESET ROLE;

-- DEVELOPMENT-ONLY NEGATIVE CONTROL / THREAT-MODEL PROOF:
-- The legacy shared atlas_api login can change this GUC and cross tenant rows.
-- Production must never use atlas_api; it must use atlas_tenant_<tenant> logins
-- tested below. This assertion intentionally documents the weaker dev boundary.
SET ROLE atlas_api;
BEGIN;
SELECT set_config('app.tenant_id', 'tenant_a', true);
SELECT set_config('app.tenant_id', 'tenant_b', true);
DO $$
BEGIN
  IF (SELECT count(*) FROM tasks WHERE tenant_id='tenant_b') <> 1 THEN
    RAISE EXCEPTION 'threat-model negative control changed: expected current GUC spoofing proof';
  END IF;
END $$;
ROLLBACK;
RESET ROLE;

-- Authenticated principal isolation: a tenant login cannot switch tenants by changing a GUC.
SET SESSION AUTHORIZATION atlas_tenant_tenant_a;
BEGIN;
SELECT set_config('app.tenant_id', 'tenant_b', true);
DO $$
BEGIN
  IF (SELECT count(*) FROM tasks) <> 1 THEN
    RAISE EXCEPTION 'authenticated-principal isolation failed: unfiltered query crossed tenant boundary';
  END IF;
  IF (SELECT count(*) FROM tasks WHERE tenant_id='tenant_b') <> 0 THEN
    RAISE EXCEPTION 'authenticated-principal isolation failed: tenant A read tenant B';
  END IF;
  BEGIN
    INSERT INTO tasks (tenant_id, kind, input, status) VALUES ('tenant_b', 'echo', '{}', 'queued');
    RAISE EXCEPTION 'authenticated-principal isolation failed: tenant A inserted for tenant B';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF session_user <> 'atlas_tenant_tenant_a' THEN
    RAISE EXCEPTION 'unexpected session_user';
  END IF;
  IF pg_has_role(session_user, 'atlas_api', 'MEMBER') OR pg_has_role(session_user, 'atlas_worker', 'MEMBER') THEN
    RAISE EXCEPTION 'tenant API login has membership in a legacy global role';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = session_user AND (rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls)) THEN
    RAISE EXCEPTION 'tenant API login has a privileged role attribute';
  END IF;
  IF has_table_privilege(session_user, 'tasks', 'UPDATE') OR has_table_privilege(session_user, 'tasks', 'DELETE') THEN
    RAISE EXCEPTION 'tenant API login has excessive task mutation privileges';
  END IF;
  IF pg_has_role(session_user, 'atlas_tenant_tenant_b', 'MEMBER') THEN
    RAISE EXCEPTION 'tenant A unexpectedly has membership in tenant B role';
  END IF;
  BEGIN
    INSERT INTO idempotency_keys(tenant_id,key,request_hash,task_id,expires_at)
    VALUES ('tenant_a','cross-tenant-ref-001',repeat('b',64),'00000000-0000-0000-0000-00000000000b',now()+interval '1 day');
    RAISE EXCEPTION 'tenant A unexpectedly created a cross-tenant task reference';
  EXCEPTION
    WHEN foreign_key_violation THEN NULL;
    WHEN insufficient_privilege THEN NULL;
  END;
END $$;
ROLLBACK;
RESET SESSION AUTHORIZATION;

-- Production worker principals are tenant-scoped too; the worker cannot claim another tenant's task.
SET SESSION AUTHORIZATION atlas_worker_tenant_a;
BEGIN;
SELECT set_config('app.tenant_id', 'tenant_b', true);
DO $$
DECLARE affected_rows integer;
BEGIN
  IF (SELECT count(*) FROM tasks) <> 1 THEN
    RAISE EXCEPTION 'tenant A worker unfiltered task query crossed tenant boundary';
  END IF;
  IF (SELECT count(*) FROM tasks WHERE tenant_id='tenant_b') <> 0 THEN
    RAISE EXCEPTION 'tenant A worker can see tenant B tasks';
  END IF;
  UPDATE tasks SET updated_at=now() WHERE id='00000000-0000-0000-0000-00000000000a';
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 1 THEN
    RAISE EXCEPTION 'tenant A worker cannot update its own task';
  END IF;
  IF pg_has_role(session_user, 'atlas_worker_tenant_b', 'MEMBER') OR pg_has_role(session_user, 'atlas_api', 'MEMBER') OR pg_has_role(session_user, 'atlas_worker', 'MEMBER') THEN
    RAISE EXCEPTION 'tenant A worker has membership in another/global role';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = session_user AND (rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls)) THEN
    RAISE EXCEPTION 'tenant worker login has a privileged role attribute';
  END IF;
  IF has_table_privilege(session_user, 'tasks', 'DELETE') OR has_table_privilege(session_user, 'tasks', 'INSERT') THEN
    RAISE EXCEPTION 'tenant worker login has excessive task mutation privileges';
  END IF;
  UPDATE tasks SET updated_at=now() WHERE id='00000000-0000-0000-0000-00000000000b';
  GET DIAGNOSTICS affected_rows = ROW_COUNT;
  IF affected_rows <> 0 THEN
    RAISE EXCEPTION 'tenant A worker updated tenant B task';
  END IF;
  INSERT INTO audit_events(tenant_id,aggregate_id,event_type,actor,payload)
    VALUES ('tenant_a','00000000-0000-0000-0000-00000000000a','test.worker','tenant_a_worker','{}');
  BEGIN
    INSERT INTO audit_events(tenant_id,aggregate_id,event_type,actor,payload)
      VALUES ('tenant_b','00000000-0000-0000-0000-00000000000b','test.worker','tenant_a_worker','{}');
    RAISE EXCEPTION 'tenant A worker inserted tenant B audit event';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;
ROLLBACK;
RESET SESSION AUTHORIZATION;
