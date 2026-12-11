#!/usr/bin/env bash
set -euo pipefail

# Creates an EMPTY D1 database from the current schema-only snapshot.
# Defaults to local. Remote use requires an explicit confirmation variable.

DB_NAME="${DB_NAME:-fairprocess}"
D1_TARGET="${D1_TARGET:---local}"
SCHEMA_FILE="${SCHEMA_FILE:-../../database/d1/fresh-schema.sql}"
MIGRATIONS_DIR="${MIGRATIONS_DIR:-../../database/d1/migrations}"

if [[ "$D1_TARGET" != "--local" && "$D1_TARGET" != "--remote" ]]; then
  echo "ERROR: D1_TARGET must be --local or --remote." >&2
  exit 2
fi

if [[ "$D1_TARGET" == "--remote" && "${CONFIRM_REMOTE_D1_BOOTSTRAP:-}" != "YES" ]]; then
  echo "ERROR: remote bootstrap requires CONFIRM_REMOTE_D1_BOOTSTRAP=YES." >&2
  exit 2
fi

if [[ ! -f "$SCHEMA_FILE" ]]; then
  echo "ERROR: schema snapshot not found: $SCHEMA_FILE" >&2
  exit 2
fi

run_json() { npx wrangler d1 execute "$DB_NAME" "$D1_TARGET" --json "$@"; }
run_file() { npx wrangler d1 execute "$DB_NAME" "$D1_TARGET" --file="$1"; }
json_first_count() {
  python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["results"][0]["count"])'
}

TABLE_COUNT="$(run_json --command "SELECT COUNT(*) AS count FROM sqlite_schema WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '_cf_%';" | json_first_count)"

if [[ "$TABLE_COUNT" != "0" ]]; then
  echo "ERROR: database is not empty ($TABLE_COUNT application tables). Refusing to overwrite it." >&2
  exit 1
fi

if [[ ! -d "$MIGRATIONS_DIR" ]]; then
  echo "ERROR: migrations directory not found: $MIGRATIONS_DIR" >&2
  exit 2
fi

echo "Initializing empty D1 '$DB_NAME' using the schema-only baseline ($D1_TARGET)."
run_file "$SCHEMA_FILE"

JOURNAL_FILE="$(mktemp)"
trap 'rm -f "$JOURNAL_FILE"' EXIT
MIGRATION_COUNT=0
for migration in "$MIGRATIONS_DIR"/*.sql; do
  [[ -f "$migration" ]] || continue
  name="$(basename "$migration")"
  escaped_name="${name//\'/\'\'}"
  printf "INSERT OR IGNORE INTO d1_migrations (name) VALUES ('%s');\n" "$escaped_name" >> "$JOURNAL_FILE"
  MIGRATION_COUNT=$((MIGRATION_COUNT + 1))
done
run_file "$JOURNAL_FILE"

SUMMARY_SQL="SELECT (SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '_cf_%') AS table_count, (SELECT COUNT(*) FROM d1_migrations) AS migration_count, (SELECT COUNT(*) FROM users) AS user_count, (SELECT COUNT(*) FROM organizations) AS organization_count, (SELECT COUNT(*) FROM cases) AS case_count;"
RESULT="$(run_json --command "$SUMMARY_SQL" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)[0]["results"][0]))')"

echo "Fresh D1 schema initialized: $RESULT"
echo "Migration journal seeded with $MIGRATION_COUNT current migration names."
echo "No production records, users, credentials, or secrets were copied."
