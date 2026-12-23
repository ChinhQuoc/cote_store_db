# Database setup

Use a dedicated PostgreSQL 16 instance or a server with unused target names. DEV uses ecommerce_dev and QA uses ecommerce_qa. Login names append _migrator, _app and _readonly to the database name. Never share passwords.

Use UTF-8 KEY=value lines without quotes, expansion or trailing comments. DB_HOST is the hostname reachable from containers. For Windows use host.docker.internal. Check listen_addresses, firewall and pg_hba.conf for the specific Docker subnet. Use SCRAM authentication. DB_PORT defaults in templates to 5432. SSL_MODE accepts disable for isolated local use, require or verify-full.

ADMIN_USER and ADMIN_PASSWORD are used only for bootstrap. Use a provisioning account able to create databases and roles, connect to postgres and manage the new database. Set distinct MIGRATOR_PASSWORD, APP_PASSWORD and READONLY_PASSWORD. Keep secrets out of Git and supply only the credentials required for later operations. Docker administrators can inspect container environment variables. Use a trusted runner.

Bootstrap creates roles and the database, restricts public access and creates migration as the migrator. A repeat run verifies the ownership marker. Partial or unrelated resources require manual review. V001 creates app and grants defaults for future objects created by the migrator. The backend uses app schema and the app login. Disable TypeORM synchronize, migrationsRun and dropSchema.

## AWS RDS

Run the clients on a trusted runner with private VPC connectivity. Allow the runner security group to reach the RDS port. Set DB_HOST to the RDS endpoint, select verify-full and mount the current RDS CA bundle as root.crt under the effective user's .postgresql directory in both clients. Test certificate verification before deployment. Inject secrets at runtime from an authorized secret store. Verify provisioning permissions with the RDS administrator. No AWS resources are created by this project.
