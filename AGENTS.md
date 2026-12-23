# Database agent rules

- Inspect existing versions and pending branches before assigning a number.
- Never edit, delete or rename applied migrations.
- Use Flyway for schema changes. Bootstrap only provisions the database, security and migration schema.
- No Prisma, TypeORM migrations or ORM schema synchronization.
- Never run automatic clean or repair. Never commit credentials.
- Write readable, maintainable SQL with explicit schemas and snake_case names.
- Keep DEV and QA seeds separate. Use only disposable PostgreSQL for tests.
- Run scripts/test-migrations.ps1 and report any unverified checks.
