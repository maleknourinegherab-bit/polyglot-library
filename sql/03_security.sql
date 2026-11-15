SET search_path TO library;

-- RBAC Roles Definition
DO $$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='app_read') THEN CREATE ROLE app_read LOGIN PASSWORD 'read123'; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='app_write') THEN CREATE ROLE app_write LOGIN PASSWORD 'write123'; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='admin') THEN CREATE ROLE admin LOGIN PASSWORD 'admin123'; END IF;
END $$;

-- Schema-level Grants
GRANT USAGE ON SCHEMA library TO app_read, app_write, admin;
GRANT SELECT ON ALL TABLES IN SCHEMA library TO app_read;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA library TO app_write;
GRANT ALL ON ALL TABLES IN SCHEMA library TO admin;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA library TO app_write, admin;

-- Explicit privilege restriction: app_write cannot delete historical loan records
REVOKE DELETE ON loan FROM app_write;

-- Row-Level Security (RLS) on loan: patrons only view their own loans
-- If session setting app.member_id is empty or unset, NULLIF returns NULL -> 0 rows returned (strict zero-leakage)
ALTER TABLE loan ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS loan_member_policy ON loan;
CREATE POLICY loan_member_policy ON loan FOR SELECT TO app_read
USING (member_id = NULLIF(current_setting('app.member_id', true), '')::INT);

-- Permissive policy for staff operations (app_write)
DROP POLICY IF EXISTS loan_write_all ON loan;
CREATE POLICY loan_write_all ON loan FOR ALL TO app_write
USING (true) WITH CHECK (true);

-- FORCE ROW LEVEL SECURITY enforces RLS policies even for the table owner
ALTER TABLE loan FORCE ROW LEVEL SECURITY;

-- Grant BYPASSRLS attribute to admin role for reporting, maintenance, and audits
ALTER ROLE admin BYPASSRLS;
