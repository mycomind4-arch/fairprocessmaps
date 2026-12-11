# FairProcessMaps D1 Database

## Provision a completely new database

The historical numbered migration chain is not a clean-from-zero chain: early
migrations assume tables and columns from a legacy schema snapshot. Running
Wrangler migrations directly against an empty D1 database fails. The current
production DDL is therefore kept as a schema-only baseline in fresh-schema.sql.

From frontend/web, initialize an empty database:

    # Local development (safe default)
    bash ../../scripts/bootstrap-fresh-d1.sh

    # A genuinely new remote D1 database, only after verifying it is empty
    D1_TARGET=--remote CONFIRM_REMOTE_D1_BOOTSTRAP=YES bash ../../scripts/bootstrap-fresh-d1.sh

The fresh bootstrap:
- refuses to overwrite any non-empty database;
- applies only table/index definitions (no user or case records);
- seeds the Wrangler migration journal with the current migration filenames;
- copies no production data, credentials, or secrets.

The script defaults to --local. Remote use requires the explicit confirmation
variable. Do not run it against the existing production database.

## Existing production database

The live database already has its migration journal and application data. For
normal schema changes, add a new numbered SQL migration and apply it with:

    wrangler d1 migrations apply fairprocess --remote

Review the migration and the target database before running it. Never replay
old migrations or edit a migration that has already been applied.

## Legacy migration-journal repair

bootstrap-d1-migrations.sh is retained for an older database that already has
the legacy baseline tables but is missing its migration journal. It is not the
fresh-install path. It supports D1_TARGET=--local or --remote; inspect its
preconditions before use.

## Maintaining the fresh schema snapshot

Whenever a new migration is applied to production, refresh fresh-schema.sql
from a schema-only D1 export (no_data=true), review the resulting DDL, and
commit the snapshot with the migration. Never include exported table contents.

## Migration rules

1. Never edit an already-applied migration.
2. Add a new numbered migration for every schema change.
3. A migration failure must fail deployment.
4. Migrations must be safe to run exactly once through Wrangler's migration system.
5. Destructive changes require an explicit data migration and rollback/restore plan.
6. New application code must target the canonical Case model rather than introducing new Project-centric tables.
