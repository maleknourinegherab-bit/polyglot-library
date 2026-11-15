
SET search_path TO library;
-- Roles
DO $$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='app_read') THEN CREATE ROLE app_read LOGIN PASSWORD 'read123'; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='app_write') THEN CREATE ROLE app_write LOGIN PASSWORD 'write123'; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='admin') THEN CREATE ROLE admin LOGIN PASSWORD 'admin123'; END IF;
END $$;

GRANT USAGE ON SCHEMA library TO app_read, app_write, admin;
GRANT SELECT ON ALL TABLES IN SCHEMA library TO app_read;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA library TO app_write;
GRANT ALL ON ALL TABLES IN SCHEMA library TO admin;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA library TO app_write, admin;
REVOKE DELETE ON loan FROM app_write; -- exemple REVOKE

-- Row-Level Security sur loan : un membre ne voit que ses propres loans
-- Si la variable app.member_id est absente ou vide, NULLIF retourne NULL -> 0 ligne retournee (etancheite stricte)
ALTER TABLE loan ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS loan_member_policy ON loan;
CREATE POLICY loan_member_policy ON loan FOR SELECT TO app_read
USING (member_id = NULLIF(current_setting('app.member_id', true), '')::INT);

-- Politique permissive pour app_write sur loan (gestion par les bibliothecaires/services)
DROP POLICY IF EXISTS loan_write_all ON loan;
CREATE POLICY loan_write_all ON loan FOR ALL TO app_write
USING (true) WITH CHECK (true);

-- FORCE ROW LEVEL SECURITY applique les regles meme pour le proprietaire de la table
ALTER TABLE loan FORCE ROW LEVEL SECURITY;

-- Attribution du privilege BYPASSRLS au role admin pour l'administration et les audits
ALTER ROLE admin BYPASSRLS;
