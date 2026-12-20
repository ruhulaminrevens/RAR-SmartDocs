#!/usr/bin/env bash
# Apply migrations to a throwaway database and run SQL tests.
# Needs psql and a PostgreSQL 15+ server you control (local or CI service).
# DATABASE_URL must point at a server where this user may create databases.
# Never point it at a real Supabase project.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE_URL="${DATABASE_URL:-postgresql://postgres@localhost:5432/postgres}"
TEST_DB="${TEST_DB:-smartdocs_test}"

case "$BASE_URL" in
  *supabase.co*|*supabase.com*) echo "Refusing to run tests against a hosted Supabase URL" >&2; exit 2 ;;
esac

psql "$BASE_URL" -v ON_ERROR_STOP=1 -qc "drop database if exists \"$TEST_DB\"" -c "create database \"$TEST_DB\""
TEST_URL="$(printf '%s' "$BASE_URL" | sed -E "s#/[^/?]*(\?|$)#/$TEST_DB\1#")"

run() { psql "$TEST_URL" -v ON_ERROR_STOP=1 -q -f "$1"; }

run "$ROOT/supabase/tests/00_supabase_shim.sql"
for f in "$ROOT"/supabase/migrations/*.sql; do
  echo "migrate: $(basename "$f")"
  run "$f"
done
psql "$TEST_URL" -1 -v ON_ERROR_STOP=1 -q -f "$ROOT/scripts/ten_seats.sql"
for f in "$ROOT"/supabase/tests/*.test.sql; do
  echo "test: $(basename "$f")"
  run "$f"
done
