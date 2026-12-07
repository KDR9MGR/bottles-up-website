# Shared by the guards of migrations that replace LIVE functions and also change tables, so they cannot be run twice. Their first
# statement refuses unless every function they replace is exactly the version they were written against:
#
#   the version before them (also with Windows line endings and other indentation)       -> applied
#   ANY one hand-edited, not security definer, with another search_path, or missing      -> STOPS, nothing changed
#
# Works on throwaway databases of its own: one holds every migration before this one, and each case is a copy of it.
# The caller sets NAME, MIG, FUNCS (each "name|identity arguments|signature") and UNCHANGED (a query that is true while the
# migration has not been applied), then sources this.

DB="${TEST_DB_NAME:-bottlesup_test}"
BASE="${DB}_guard_base"
CASE_DB="${DB}_guard_case"
export PGOPTIONS="-c client_min_messages=warning"

fail() { echo "FAIL - migration guard ($NAME): $1"; exit 1; }
admin() { psql -X -q -v ON_ERROR_STOP=1 -d postgres "$@"; }
in_case() { psql -X -q -t -A -v ON_ERROR_STOP=1 -d "$CASE_DB" "$@"; }
in_base() { psql -X -q -v ON_ERROR_STOP=1 -d "$BASE" "$@" >/dev/null; }

admin -c "drop database if exists \"$BASE\" with (force)" -c "create database \"$BASE\""
in_base -f tests/db/00_supabase_shim.sql -f tests/db/01_prod_prerequisites.sql
[ -f "$MIG" ] || fail "$MIG is not there"
for f in $(ls supabase/migrations/*.sql | LC_ALL=C sort); do
  ts=$(basename "$f" | cut -d_ -f1)
  for shape in tests/db/prod_shapes/"$ts"_*.sql; do
    [ -e "$shape" ] || continue
    in_base -f "$shape"
  done
  [ "$f" = "$MIG" ] && break
  in_base -f "$f"
done

fresh() { admin -c "drop database if exists \"$CASE_DB\" with (force)" -c "create database \"$CASE_DB\" template \"$BASE\""; }
fn_name() { echo "$1" | cut -d'|' -f1; }
fn_args() { echo "$1" | cut -d'|' -f2; }
fn_sig() { echo "$1" | cut -d'|' -f3; }
fp() {
  in_case -c "select md5(btrim(regexp_replace(p.prosrc, '\s+', ' ', 'g')) || '|' || p.prosecdef::text || '|' || coalesce(p.proconfig::text, ''))
              from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname = 'public' and p.proname = '$(fn_name "$1")' and pg_get_function_identity_arguments(p.oid) = '$(fn_args "$1")'"
}
declared() { grep -E "^      \('$(fn_name "$1")'" "$MIG" | grep -oE "[0-9a-f]{32}"; }
definition() { in_case -c "select pg_get_functiondef('public.$(fn_name "$1")($(fn_sig "$1"))'::regprocedure)"; echo ';'; }
snapshot() { local f; for f in "${FUNCS[@]}"; do printf '%s=%s;' "$(fn_name "$f")" "$(fp "$f")"; done; }
run_mig() { OUT=$(psql -X -v ON_ERROR_STOP=1 -d "$CASE_DB" -f "$MIG" 2>&1) && RC=0 || RC=$?; }

# 1. The fingerprints the migration declares are those of the versions before it, and on those it applies.
fresh
for f in "${FUNCS[@]}"; do
  [ "$(fp "$f")" = "$(declared "$f")" ] || fail "it declares '$(declared "$f")' for $(fn_name "$f"), but the version before it is $(fp "$f")"
done
[ "$(in_case -c "$UNCHANGED")" = "t" ] || fail "test setup: the database before it should count as unchanged"
run_mig
[ "$RC" = "0" ] || fail "it failed on the versions it was written against: $OUT"
[ "$(in_case -c "$UNCHANGED")" = "f" ] || fail "test setup: after it ran the database should count as changed"

# 2. Formatting is not drift.
fresh
for f in "${FUNCS[@]}"; do
  definition "$f" | sed 's/^  /      /' | awk '{ printf "%s\r\n", $0 }' | in_case >/dev/null
  [ "$(fp "$f")" = "$(declared "$f")" ] || fail "test setup: a reformatted $(fn_name "$f") should fingerprint as before"
done
run_mig
[ "$RC" = "0" ] || fail "reformatted copies were treated as drift: $OUT"

# 3. For EACH function: hand-edited, not security definer, another search_path, missing -> STOP, nothing changed.
for target in "${FUNCS[@]}"; do
  for variant in hand_edit invoker search_path missing; do
    fresh
    case "$variant" in
      hand_edit)   definition "$target" | awk '{ print } /^AS \$function\$/ { print "-- a hotfix someone made directly in the database" }' | in_case >/dev/null ;;
      invoker)     definition "$target" | sed '1,/^AS \$function\$/ s/ SECURITY DEFINER//' | in_case >/dev/null ;;
      search_path) definition "$target" | sed "1,/^AS \\\$function\\\$/ s/SET search_path TO 'public'/SET search_path TO 'public', 'pg_temp'/" | in_case >/dev/null ;;
      missing)     in_case -c "drop function public.$(fn_name "$target")($(fn_sig "$target"))" >/dev/null ;;
    esac
    if [ "$variant" != "missing" ]; then
      [ "$(fp "$target")" != "$(declared "$target")" ] || fail "test setup: the $variant copy of $(fn_name "$target") should differ"
    fi
    BEFORE_RUN=$(snapshot)
    run_mig
    [ "$RC" != "0" ] || fail "$(fn_name "$target") ($variant): it went ahead on a version it does not recognise"
    if [ "$variant" = "missing" ]; then
      echo "$OUT" | grep -q "does not exist" || fail "$(fn_name "$target") (missing): expected 'does not exist', got: $OUT"
    else
      echo "$OUT" | grep -q "differs from the version" || fail "$(fn_name "$target") ($variant): expected 'differs', got: $OUT"
    fi
    echo "$OUT" | grep -q "Nothing was changed" || fail "$(fn_name "$target") ($variant): the error should say nothing was changed"
    [ "$(snapshot)" = "$BEFORE_RUN" ] || fail "$(fn_name "$target") ($variant): it stopped but still changed a function"
    [ "$(in_case -c "$UNCHANGED")" = "t" ] || fail "$(fn_name "$target") ($variant): it stopped but still changed a table"
  done
done

admin -c "drop database if exists \"$CASE_DB\" with (force)" -c "drop database if exists \"$BASE\" with (force)"
echo "ok - $NAME: applies only when every function it replaces is exactly the version it was written against (also reformatted), and stops with nothing changed on any hand-edited, not security definer, differently pathed or missing one"
