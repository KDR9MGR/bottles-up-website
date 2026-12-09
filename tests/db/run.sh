#!/usr/bin/env bash
# Database tests: replay the committed migrations on a plain Postgres, then run
# the SQL tests against check-in, one-time codes and row-level security.
#
#   tests/db/run.sh              run the suite against the migrations as committed
#   tests/db/run.sh --with-fix   also apply supabase/proposed/*.sql first, to prove each proposed
#                                fix makes its known-bug checks pass for real. (Nothing is
#                                proposed right now: the checkin_ticket fix is a migration.)
#
# Connects with the standard libpq variables (PGHOST, PGPORT, PGUSER, PGPASSWORD).
# Needs `psql` and a Postgres whose user may create databases and roles (a CI
# service container is fine). Creates a throwaway database, "bottlesup_test" by
# default (override with TEST_DB_NAME). Never point this at a real project.
set -euo pipefail
cd "$(dirname "$0")/../.."
export LC_ALL=C
DB="${TEST_DB_NAME:-bottlesup_test}"
WITH_FIX=0; [ "${1:-}" = "--with-fix" ] && WITH_FIX=1
NPROP=0

psql_admin() { psql -X -q -v ON_ERROR_STOP=1 -d postgres "$@"; }
psql_db()    { psql -X -q -v ON_ERROR_STOP=1 -d "$DB" "$@"; }
strip()      { sed -E 's/^psql:[^ ]+:[0-9]+: NOTICE:  //'; }

echo "==> creating database $DB"
psql_admin -c "drop database if exists \"$DB\" with (force)" -c "create database \"$DB\""

echo "==> supabase shim and production prerequisites"
psql_db -f tests/db/00_supabase_shim.sql -f tests/db/01_prod_prerequisites.sql

COUNT=$(ls supabase/migrations/*.sql | wc -l | tr -d ' ')
echo "==> replaying $COUNT migrations (byte order, like the migration runner)"
for f in $(ls supabase/migrations/*.sql | LC_ALL=C sort); do
  # A migration that builds on tables or columns that exist only in production gets them first, from
  # tests/db/prod_shapes/<the migration's timestamp>_*.sql (see the README there).
  ts=$(basename "$f" | cut -d_ -f1)
  for shape in tests/db/prod_shapes/"$ts"_*.sql; do
    [ -e "$shape" ] || continue
    echo "    (production-only shapes for $(basename "$f"): $(basename "$shape"))"
    PGOPTIONS='-c client_min_messages=warning' psql_db -f "$shape" >/dev/null || { echo "PROD SHAPES FAILED: $shape"; exit 1; }
  done
  PGOPTIONS='-c client_min_messages=warning' psql_db -f "$f" >/dev/null || { echo "MIGRATION FAILED: $f"; exit 1; }
done

if [ "$WITH_FIX" = "1" ]; then
  # nullglob + the ${var+...} form keep this working when there are no proposals (an empty array is an error in bash 3.2).
  shopt -s nullglob
  proposals=(supabase/proposed/*.sql)
  shopt -u nullglob
  NPROP=${#proposals[@]}
  if [ "${#proposals[@]}" = "0" ]; then echo "==> no proposed fixes to apply (supabase/proposed has none)"; fi
  for f in ${proposals[@]+"${proposals[@]}"}; do
    echo "==> applying PROPOSED fix: $(basename "$f")"
    PGOPTIONS='-c client_min_messages=warning' psql_db -f "$f" >/dev/null || { echo "PROPOSED FIX FAILED: $f"; exit 1; }
  done
  export PGOPTIONS='-c tests.fix_applied=on'
fi

echo "==> helpers and fixtures"
psql_db -f tests/db/02_test_helpers.sql -f tests/db/03_fixtures.sql

echo "==> tests"
assertions=0
for t in $(ls tests/db/tests/*.sql | LC_ALL=C sort); do
  echo "--- $(basename "$t")"
  out=$(psql_db -f "$t" 2>&1) || { echo "$out" | strip; echo "FAILED: $t"; exit 1; }
  echo "$out" | strip | grep '^ok - ' | sed 's/^/    /' || true
  assertions=$((assertions + $(echo "$out" | grep -c 'NOTICE:  ok - ')))
done

echo "--- concurrency.sh"
bash tests/db/concurrency.sh

echo "--- concurrency_outbox.sh"
bash tests/db/concurrency_outbox.sh

echo "--- concurrency_walkin.sh"
bash tests/db/concurrency_walkin.sh

echo "--- concurrency_checkout.sh"
bash tests/db/concurrency_checkout.sh

echo "--- concurrency_partial_delivery.sh"
bash tests/db/concurrency_partial_delivery.sh

echo "--- concurrency_group_admission.sh"
bash tests/db/concurrency_group_admission.sh

echo "--- concurrency_floor.sh"
bash tests/db/concurrency_floor.sh

echo "--- concurrency_door_sales.sh"
bash tests/db/concurrency_door_sales.sh

echo "--- concurrency_oversold.sh"
bash tests/db/concurrency_oversold.sh

echo "--- concurrency_settlement_adjustments.sh"
bash tests/db/concurrency_settlement_adjustments.sh

echo "--- concurrency_report_jobs.sh"
bash tests/db/concurrency_report_jobs.sh

echo "--- concurrency_rename_business.sh"
bash tests/db/concurrency_rename_business.sh

echo "--- migration_guard.sh"
bash tests/db/migration_guard.sh

echo "--- migration_guard_verify.sh"
bash tests/db/migration_guard_verify.sh

echo "--- migration_guard_september.sh"
bash tests/db/migration_guard_september.sh

echo "--- migration_guard_door_staff.sh"
bash tests/db/migration_guard_door_staff.sh

echo "--- migration_guard_who_can_message.sh"
bash tests/db/migration_guard_who_can_message.sh

echo "--- migration_guard_floor.sh"
bash tests/db/migration_guard_floor.sh

echo "--- migration_guard_accepted.sh"
bash tests/db/migration_guard_accepted.sh

echo "--- migration_guard_refund_receipt.sh"
bash tests/db/migration_guard_refund_receipt.sh

echo "--- migration_guard_account_deletion.sh"
bash tests/db/migration_guard_account_deletion.sh

echo "--- migration_guard_account_deletion_legacy.sh"
bash tests/db/migration_guard_account_deletion_legacy.sh

echo "--- migration_guard_signup_without_email.sh"
bash tests/db/migration_guard_signup_without_email.sh

echo "--- migration_guard_profile_date_of_birth.sh"
bash tests/db/migration_guard_profile_date_of_birth.sh

echo "--- migration_guard_event_content.sh"
bash tests/db/migration_guard_event_content.sh

echo "==> all database tests passed ($assertions assertions + the concurrency and migration-guard scripts)$([ "$WITH_FIX" = "1" ] && echo " with $NPROP proposed fix(es) applied")"
