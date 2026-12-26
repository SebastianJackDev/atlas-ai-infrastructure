\set ON_ERROR_STOP on
-- Set ATLAS_TENANT_ID and ATLAS_WORKER_DB_PASSWORD in the protected admin environment; do not pass passwords on the command line.
\getenv tenant_id ATLAS_TENANT_ID
\getenv tenant_password ATLAS_WORKER_DB_PASSWORD
SELECT (:'tenant_id' ~ '^[a-zA-Z0-9_-]{1,50}$' AND length(:'tenant_password') >= 32) AS input_valid \gset
\if :input_valid
\else
  \echo 'tenant_id must be 1-50 safe characters and tenant_password must be at least 32 characters'
  \quit 3
\endif
SELECT format('CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE INHERIT NOBYPASSRLS NOREPLICATION PASSWORD %L', 'atlas_worker_' || :'tenant_id', :'tenant_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'atlas_worker_' || :'tenant_id') \gexec
SELECT format('ALTER ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE INHERIT NOBYPASSRLS NOREPLICATION PASSWORD %L', 'atlas_worker_' || :'tenant_id', :'tenant_password') \gexec
SELECT EXISTS (
  SELECT 1 FROM pg_auth_members m
  JOIN pg_roles member_role ON member_role.oid = m.member
  JOIN pg_roles granted_role ON granted_role.oid = m.roleid
  WHERE member_role.rolname = 'atlas_worker_' || :'tenant_id'
    AND granted_role.rolname <> 'atlas_worker_tenant_template'
) AS has_unexpected_membership \gset
\if :has_unexpected_membership
  \echo 'worker login has unexpected role memberships; remove them before provisioning'
  \quit 4
\endif
SELECT EXISTS (
  SELECT 1 FROM pg_roles r
  WHERE r.rolname = 'atlas_worker_' || :'tenant_id'
    AND (
      EXISTS (SELECT 1 FROM pg_class c WHERE c.relowner = r.oid)
      OR EXISTS (SELECT 1 FROM pg_namespace n WHERE n.nspowner = r.oid)
      OR EXISTS (SELECT 1 FROM pg_database d WHERE d.datdba = r.oid)
      OR EXISTS (SELECT 1 FROM pg_proc f WHERE f.proowner = r.oid)
      OR EXISTS (SELECT 1 FROM pg_type t WHERE t.typowner = r.oid)
      OR EXISTS (SELECT 1 FROM pg_largeobject_metadata l WHERE l.lomowner = r.oid)
    )
) AS owns_database_objects \gset
\if :owns_database_objects
  \echo 'worker login owns database objects; transfer ownership to a separate schema owner first'
  \quit 5
\endif
SELECT format('REVOKE ALL PRIVILEGES ON SCHEMA public FROM %I', 'atlas_worker_' || :'tenant_id') \gexec
SELECT format('REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM %I', 'atlas_worker_' || :'tenant_id') \gexec
SELECT format('REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM %I', 'atlas_worker_' || :'tenant_id') \gexec
SELECT format('GRANT atlas_worker_tenant_template TO %I', 'atlas_worker_' || :'tenant_id') \gexec
