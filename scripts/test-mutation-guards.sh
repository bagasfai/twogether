#!/usr/bin/env bash
# Mutation pass over the database's safety net: for every RLS policy and every
# trigger, break it on the local stack, run the pgTAP suite, and restore it.
# A mutation the suite still passes on ("SURVIVED") is a guard no test proves.
#
# Mutations:
#   policy:drop    drop the policy
#   policy:loosen  rewrite its USING / WITH CHECK to (true)
#   trigger:drop   drop the trigger
#
# Not covered here: advisory locks (pgTAP runs single-connection, so it cannot
# see them; use scripts/test-concurrent-*.sh), and raise-removal inside guard
# functions (trigger:drop covers whether the guard is wired at all).
#
# Env:
#   ONLY=<regex>   only run mutations whose id matches (grep -E)
#   DB_URL=<url>   override the CLI-derived local URL
#
# Requires a running local stack (npx supabase start). Local only.
set -euo pipefail

DB_URL="${DB_URL:-$(npx --no-install supabase status -o env | sed -n 's/^DB_URL="\(.*\)"$/\1/p')}"
[ -n "$DB_URL" ] || { echo "FAIL: could not determine DB_URL; is the stack running?"; exit 1; }

case "$DB_URL" in
  *127.0.0.1*|*localhost*) ;;
  *) echo "FAIL: $DB_URL is not a local database. Refusing to mutate it."; exit 1 ;;
esac

GUARD=$(psql "$DB_URL" -At -c \
  "select coalesce(to_regclass('public.participants') is not null
                   and to_regproc('public.register_for_session') is not null, false)")
[ "$GUARD" = "t" ] || {
  echo "FAIL: $DB_URL is not this project's database (no participants table / register_for_session)."
  exit 1
}

ONLY="${ONLY:-}"
WORKDIR=$(mktemp -d)
REPORT="$WORKDIR/report.txt"
CURRENT_RESTORE=""

restore_current() {
  if [ -n "$CURRENT_RESTORE" ]; then
    echo "Restoring the mutation in flight..."
    if ! psql "$DB_URL" -v ON_ERROR_STOP=1 -q -c "$CURRENT_RESTORE" >/dev/null; then
      echo "WARN: restore failed. Run 'npx supabase db reset' to get a clean database."
    fi
    CURRENT_RESTORE=""
  fi
}
trap 'restore_current; exit 130' INT TERM
trap 'restore_current' EXIT

b64() { base64 -d <<<"$1"; }

count_guards() {
  psql "$DB_URL" -At -c "
    select (select count(*) from pg_policies where schemaname in ('public', 'storage'))
        || '/' ||
           (select count(*) from pg_trigger t
              join pg_proc p on p.oid = t.tgfoid
              join pg_namespace n on n.oid = p.pronamespace
             where not t.tgisinternal and n.nspname = 'public')"
}

echo "Baseline: running the pgTAP suite unmutated..."
if ! npx supabase test db >"$WORKDIR/baseline.log" 2>&1; then
  echo "FAIL: the suite is red before any mutation. See $WORKDIR/baseline.log"
  exit 1
fi
BASELINE_COUNT=$(count_guards)

psql "$DB_URL" -At -F $'\t' >"$WORKDIR/mutations.tsv" <<'SQL'
with pol as (
  select
    format('%s.%s.%s', schemaname, tablename, policyname) as name,
    format('drop policy %I on %I.%I', policyname, schemaname, tablename) as drop_sql,
    format('create policy %I on %I.%I as %s for %s to %s%s%s',
           policyname, schemaname, tablename, permissive, cmd,
           (select string_agg(case when r = 'public' then 'public' else quote_ident(r) end, ', ')
              from unnest(roles) r),
           coalesce(' using (' || qual || ')', ''),
           coalesce(' with check (' || with_check || ')', '')) as create_sql,
    case
      when cmd = 'INSERT' and with_check is distinct from 'true'
        then format('alter policy %I on %I.%I with check (true)', policyname, schemaname, tablename)
      when cmd in ('SELECT', 'DELETE') and qual is distinct from 'true'
        then format('alter policy %I on %I.%I using (true)', policyname, schemaname, tablename)
      when cmd in ('UPDATE', 'ALL')
           and (qual is distinct from 'true' or coalesce(with_check, 'true') <> 'true')
        then format('alter policy %I on %I.%I using (true)%s', policyname, schemaname, tablename,
                    case when with_check is not null then ' with check (true)' else '' end)
    end as loosen_sql
  from pg_policies
  where schemaname in ('public', 'storage')
),
trg as (
  select
    format('%s.%s', t.tgrelid::regclass, t.tgname) as name,
    format('drop trigger %I on %s', t.tgname, t.tgrelid::regclass) as drop_sql,
    pg_get_triggerdef(t.oid) as create_sql
  from pg_trigger t
  join pg_proc p on p.oid = t.tgfoid
  join pg_namespace n on n.oid = p.pronamespace
  where not t.tgisinternal and n.nspname = 'public'
),
m as (
  select 'policy:drop:' || name as id, drop_sql as mutate, create_sql as restore from pol
  union all
  select 'policy:loosen:' || name, loosen_sql,
         drop_sql || '; ' || create_sql from pol where loosen_sql is not null
  union all
  select 'trigger:drop:' || name, drop_sql, create_sql from trg
)
select id,
       translate(encode(convert_to(mutate, 'UTF8'), 'base64'), E'\n', ''),
       translate(encode(convert_to(restore, 'UTF8'), 'base64'), E'\n', '')
from m
order by id;
SQL

TOTAL=0; KILLED=0; SURVIVED=0; ERRORS=0
: >"$REPORT"

while IFS=$'\t' read -r id mutate_b64 restore_b64; do
  if [ -n "$ONLY" ] && ! grep -Eq -- "$ONLY" <<<"$id"; then continue; fi
  TOTAL=$((TOTAL + 1))
  mutate=$(b64 "$mutate_b64")
  restore=$(b64 "$restore_b64")

  if ! psql "$DB_URL" -v ON_ERROR_STOP=1 -q -c "$mutate" >"$WORKDIR/mutate.err" 2>&1; then
    ERRORS=$((ERRORS + 1))
    echo "ERROR     $id ($(tr '\n' ' ' <"$WORKDIR/mutate.err"))" | tee -a "$REPORT"
    continue
  fi
  CURRENT_RESTORE="$restore"

  if npx supabase test db >"$WORKDIR/run.log" 2>&1; then
    SURVIVED=$((SURVIVED + 1))
    echo "SURVIVED  $id" | tee -a "$REPORT"
  else
    KILLED=$((KILLED + 1))
    echo "killed    $id"
    echo "killed    $id" >>"$REPORT"
  fi

  if ! psql "$DB_URL" -v ON_ERROR_STOP=1 -q -c "$restore" >"$WORKDIR/restore.err" 2>&1; then
    echo "FAIL: could not restore $id:"
    cat "$WORKDIR/restore.err"
    echo "Run 'npx supabase db reset' before using this database again."
    CURRENT_RESTORE=""
    exit 1
  fi
  CURRENT_RESTORE=""
done <"$WORKDIR/mutations.tsv"

AFTER_COUNT=$(count_guards)
if [ "$AFTER_COUNT" != "$BASELINE_COUNT" ]; then
  echo "FAIL: policy/trigger count changed ($BASELINE_COUNT -> $AFTER_COUNT). Run 'npx supabase db reset'."
  exit 1
fi

echo
echo "Mutations: $TOTAL  killed: $KILLED  survived: $SURVIVED  errors: $ERRORS"
echo "Report: $REPORT"
[ "$SURVIVED" -eq 0 ] && [ "$ERRORS" -eq 0 ]
