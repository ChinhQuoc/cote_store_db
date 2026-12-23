# Troubleshooting

- Check docker info and docker compose version. Confirm Linux containers, free disk space and access to both pinned images.
- For refused connections, check the selected environment, host, port, SSL mode and PostgreSQL access rules. Container localhost refers to the container.
- For a missing history schema, check bootstrap and database ownership. Run info with the intended migrator.
- For partial bootstrap, inspect pg_roles and pg_database with the administrator. Do not delete existing objects or reset credentials automatically.
- For checksum drift, compare the applied version with Git and restore the exact original file. Submit a new version for corrections.
- Pending migrations may fail standalone validation. Review info before migrating. Never bypass failed validation with automatic repair.
- A stopped test may leave a dbtest-prefixed project. Verify its exact identity before disposing of test resources.
