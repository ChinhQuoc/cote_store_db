CREATE SCHEMA app;

DO $grants$
DECLARE
    app_role text := current_database() || '_app';
    reader text := current_database() || '_readonly';
BEGIN
    EXECUTE format('GRANT USAGE ON SCHEMA app TO %I, %I', app_role, reader);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA app GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO %I', app_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA app GRANT SELECT ON TABLES TO %I', reader);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA app GRANT USAGE, SELECT ON SEQUENCES TO %I', app_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA app GRANT SELECT ON SEQUENCES TO %I', reader);
END
$grants$;
