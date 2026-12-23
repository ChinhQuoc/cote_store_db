# Migration guidelines

Bootstrap prepares migration.flyway_schema_history's parent schema. Flyway creates the metadata table. V001 alone creates app. Only V001 belongs to the foundation milestone.

Use V followed by a unique increasing number, two underscores and a snake_case description. Include related indexes, constraints and foreign keys with the table. Qualify objects with app. Run DDL as the migrator so default privileges apply. Keep test data out of migrations.

Flyway validates applied checksums before migrating. Never edit, delete or rename an applied version. Fix forward with a new migration. Use R__name.sql only for replaceable objects safe to rerun after a checksum change. Plan destructive changes across compatible releases with tested backups.

Inspect history with the migrator login.

```sql
SELECT installed_rank, version, script, checksum, installed_on, success
FROM migration.flyway_schema_history
ORDER BY installed_rank;
```
