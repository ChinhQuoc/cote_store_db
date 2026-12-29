# Ecommerce database

Database-first PostgreSQL 16 repository. Flyway Community owns schema changes. NestJS maps the resulting tables with TypeORM. DEV and QA share SQL files and keep separate data, credentials and migration histories.

```mermaid
flowchart LR
    PR[Pull request] --> Test[Temporary PostgreSQL 16]
    SQL[Reviewed migrations] --> Flyway
    Flyway --> DEV[(ecommerce_dev)]
    Flyway --> QA[(ecommerce_qa)]
    BE[NestJS with TypeORM] -->|app role| DEV
```

## Layout

- `config/` contains templates for each target.
- `migrations/versioned/` contains immutable V scripts. `migrations/repeatable/` holds replaceable views and functions.
- `seeds/dev/` and `seeds/qa/` hold optional test fixtures, outside Flyway.
- `scripts/` provides PowerShell commands. `docs/` covers setup, migrations and diagnostics.
- `docker-compose.yml` defines one-off clients and an isolated test service. `flyway.toml` configures version checks and history.
- `.github/workflows/validate.yml` runs PR tests only.

## Install and verify

Install Git, PowerShell 5.1 on Windows or PowerShell 7, and Docker with Linux containers and Compose v2 supporting `up --wait`. Clone this repository and open PowerShell in its root. No host Java or Flyway installation is needed.

```powershell
docker compose --profile test config -q
docker compose --profile test pull
./scripts/test-migrations.ps1
```

Tests create a unique Compose project with disposable storage and no published ports. They ignore local DEV and QA files.

## Schema through V008

| Version | Scope |
| --- | --- |
| V001 | Application schema and default privileges |
| V002 | Accounts and shipping addresses |
| V003 | Categories, brands and products |
| V004 | SKU prices, options and stock |
| V005 | Product images, SKU image links and publication checks |
| V006 | Guest and member carts |
| V007 | Orders, line snapshots, status history and COD payments |
| V008 | Inventory movements, balance checks and append-only permissions |

Use one transaction for each catalog update, checkout or cancellation. Deferred triggers check the final state at commit. Update stock and insert a matching movement together. The database checks the balance but does not change it automatically. The API must lock carts and SKUs, authorize ownership, check expiry, calculate prices and handle checkout retries.

See [the rollback-only commerce test](scripts/test-commerce.sql) for example writes. The test suite uses disposable databases and no business seed files.

## Configure and run

For an authorized, empty PostgreSQL 16 target, follow [database setup](docs/DATABASE_SETUP.md). Copy the matching template and fill in credentials locally before running the commands below. Bootstrap provisions logins and a database on the specified server.

```powershell
Copy-Item config/dev.env.example config/dev.env
# Edit config/dev.env before continuing
./scripts/bootstrap.ps1 -Environment dev
./scripts/info.ps1 -Environment dev
./scripts/migrate.ps1 -Environment dev
./scripts/validate.ps1 -Environment dev
./scripts/seed.ps1 -Environment dev
```

For QA, copy `config/qa.env.example` to `config/qa.env` and explicitly use `-Environment qa` with each command. Review the target and pending scripts before migration. Seed runs app-role SQL in filename order on each invocation. No fixtures ship in this phase.

## Change lifecycle

Branch from the current development branch. Check versions already merged and in open PRs. Add the next unique file using the pattern `V<number>__<description>.sql`. Run the isolated suite, submit a PR, then apply the same reviewed SQL to DEV and later QA. Run info before and validate after deployment. Check history and publish the applied version for backend mapping. No automatic deployment is configured.

See [migration guidelines](docs/MIGRATION_GUIDELINES.md), [troubleshooting](docs/TROUBLESHOOTING.md) and [RDS connectivity](docs/DATABASE_SETUP.md#aws-rds). If Docker fails, check the engine and Linux context first. If validation fails, inspect history and restore the original applied files.
