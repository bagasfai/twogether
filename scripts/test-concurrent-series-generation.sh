#!/usr/bin/env bash
set -euo pipefail

DB_URL="${DB_URL:-$(npx --no-install supabase status -o env | sed -n 's/^DB_URL="\(.*\)"$/\1/p')}"
[ -n "$DB_URL" ] || { echo "FAIL: could not determine DB_URL; is the stack running?"; exit 1; }

GUARD=$(psql "$DB_URL" -At -c \
  "select coalesce(to_regclass('public.session_series') is not null
                   and to_regproc('public.generate_series_now') is not null, false)")
[ "$GUARD" = "t" ] || {
  echo "FAIL: $DB_URL is not this project's database (no session_series / generate_series_now)."
  echo "      Refusing to run destructive statements against it."
  exit 1
}

A_SERIES="c7100000-0000-0000-0000-00000000f001"
B_SERIES="c7100000-0000-0000-0000-00000000f002"
C_SERIES="c7100000-0000-0000-0000-00000000f003"
ALL_SERIES="'$A_SERIES', '$B_SERIES', '$C_SERIES'"
ARRIVAL_SPREAD_THRESHOLD_MS="${ARRIVAL_SPREAD_THRESHOLD_MS:-50}"
A_WORKERS=20
B_GENERATORS=10
B_SKIPPERS=10
C_ROUNDS="${C_ROUNDS:-20}"

TMPDIR=$(mktemp -d)

purge_sql() {
  cat <<SQL
delete from public.sessions where series_id in ($ALL_SERIES);
delete from public.session_series where id in ($ALL_SERIES);
delete from auth.users where email like 'sgrace%@test.local';
drop table if exists public._race_arrivals;
SQL
}

cleanup() {
  if [ -n "${DB_URL:-}" ]; then
    purge_sql | psql "$DB_URL" -q >/dev/null 2>&1 || true
  fi
  rm -rf "$TMPDIR" 2>/dev/null || true
}
trap cleanup EXIT

purge_sql | psql "$DB_URL" -v ON_ERROR_STOP=1 -q

psql "$DB_URL" -v ON_ERROR_STOP=1 -q <<SQL
insert into auth.users (id, email) values
  (gen_random_uuid(), 'sgraceowner@test.local'),
  (gen_random_uuid(), 'sgracecohost@test.local');
update public.profiles set role = 'host'
 where id in (select id from auth.users where email in ('sgraceowner@test.local', 'sgracecohost@test.local'));
create table public._race_arrivals (worker text not null, arrived_at timestamptz not null);
SQL

OWNER_ID=$(psql "$DB_URL" -At -c "select id from auth.users where email = 'sgraceowner@test.local'")
COHOST_ID=$(psql "$DB_URL" -At -c "select id from auth.users where email = 'sgracecohost@test.local'")

create_series() {
  local sid=$1
  psql "$DB_URL" -v ON_ERROR_STOP=1 -q <<SQL
insert into public.session_series
  (id, title, location, first_date, start_time, end_time, court_count, max_participants, created_by)
values
  ('$sid', 'Race series', 'GOR Jakbar', (now() at time zone 'Asia/Jakarta')::date + 1,
   '19:00', '21:00', 2, 12, '$OWNER_ID');
insert into public.series_hosts (series_id, user_id, role) values ('$sid', '$COHOST_ID', 'cohost');
truncate public._race_arrivals;
SQL
}

window_count() {
  psql "$DB_URL" -At -c \
    "select count(*) from generate_series((now() at time zone 'Asia/Jakarta')::date + 1,
                                          (now() at time zone 'Asia/Jakarta')::date + 56,
                                          interval '7 days')"
}

call_worker() {
  local label=$1 uid=$2 call=$3 out=$4 start=$5
  (
    psql "$DB_URL" -q -At -v ON_ERROR_STOP=1 > "$out" 2>&1 <<SQL
\set VERBOSITY verbose
select pg_sleep_until(to_timestamp($start));
insert into public._race_arrivals (worker, arrived_at) values ('$label', clock_timestamp());
begin;
set local role authenticated;
set local request.jwt.claims = '{"sub":"$uid","role":"authenticated"}';
select 'RESULT:' || ($call);
commit;
SQL
    echo "EXIT:$?" >> "$out"
  ) &
}

arrival_spread_ms() {
  psql "$DB_URL" -At -c \
    "select coalesce(round(extract(epoch from (max(arrived_at) - min(arrived_at))) * 1000)::int, -1) from public._race_arrivals"
}

check_workers_ok() {
  local label=$1 bad=0 f
  shift
  for f in "$@"; do
    if ! grep -q "^EXIT:0$" "$f"; then
      bad=$((bad + 1))
      echo "FAIL: $label worker $(basename "$f" .out) did not succeed:"
      sed 's/^/  /' "$f"
    fi
  done
  [ "$bad" = 0 ]
}

sum_results() {
  cat "$@" | sed -n 's/^RESULT:\([0-9]*\)$/\1/p' | awk '{s += $1} END {print s + 0}'
}

check_spread() {
  local label=$1 expected=$2 arrivals spread
  arrivals=$(psql "$DB_URL" -At -c "select count(*) from public._race_arrivals")
  spread=$(arrival_spread_ms)
  echo "INFO: $label barrier spread across $arrivals arrivals: ${spread}ms (threshold ${ARRIVAL_SPREAD_THRESHOLD_MS}ms)" >&2
  if [ "$arrivals" != "$expected" ]; then
    echo "FAIL: $label expected $expected arrivals at the barrier, got $arrivals" >&2
    return 1
  fi
  if [ "$spread" -lt 0 ] || [ "$spread" -ge "$ARRIVAL_SPREAD_THRESHOLD_MS" ]; then
    echo "FAIL: $label barrier spread ${spread}ms >= ${ARRIVAL_SPREAD_THRESHOLD_MS}ms" >&2
    return 1
  fi
  echo "$spread"
}

fail=0
WINDOW=$(window_count)

A_FAIL=0
A_DIR="$TMPDIR/a"
mkdir -p "$A_DIR"
create_series "$A_SERIES"
A_START=$(psql "$DB_URL" -At -c "select extract(epoch from now() + interval '5 seconds')")
for i in $(seq 1 "$A_WORKERS"); do
  call_worker "a$i" "$OWNER_ID" "public.generate_series_now('$A_SERIES')" "$A_DIR/a$i.out" "$A_START"
done
wait

A_SPREAD=$(check_spread A "$A_WORKERS") || A_FAIL=1
check_workers_ok A "$A_DIR"/*.out || A_FAIL=1
A_SUM=$(sum_results "$A_DIR"/*.out)
IFS='|' read -r A_ROWS A_DUPES < <(psql "$DB_URL" -At -F'|' <<SQL
select
  (select count(*) from public.sessions where series_id = '$A_SERIES'),
  (select count(*) from (select occurrence_date from public.sessions where series_id = '$A_SERIES'
                          group by occurrence_date having count(*) > 1) d);
SQL
) || true
[ "$A_ROWS" = "$WINDOW" ] || { echo "FAIL: A expected $WINDOW sessions, got $A_ROWS"; A_FAIL=1; }
[ "$A_DUPES" = 0 ] || { echo "FAIL: A found $A_DUPES duplicated occurrence dates"; A_FAIL=1; }
[ "$A_SUM" = "$WINDOW" ] || { echo "FAIL: A summed return values $A_SUM, expected $WINDOW"; A_FAIL=1; }
if [ "$A_FAIL" = 0 ]; then
  echo "PASS: A $A_WORKERS concurrent generate_series_now calls: $A_ROWS sessions, no duplicates, returns sum $A_SUM, barrier spread ${A_SPREAD}ms"
else
  fail=1
fi

SKIP_PROC=$(psql "$DB_URL" -At -c "select to_regproc('public.skip_series_date') is not null")
if [ "$SKIP_PROC" != "t" ]; then
  echo "SKIP: B skip_series_date does not exist yet (Task 3)"
else
  B_FAIL=0
  B_DIR="$TMPDIR/b"
  mkdir -p "$B_DIR"
  create_series "$B_SERIES"
  B_DATE=$(psql "$DB_URL" -At -c "select (now() at time zone 'Asia/Jakarta')::date + 15")
  B_START=$(psql "$DB_URL" -At -c "select extract(epoch from now() + interval '5 seconds')")
  for i in $(seq 1 "$B_GENERATORS"); do
    call_worker "bg$i" "$OWNER_ID" "public.generate_series_now('$B_SERIES')" "$B_DIR/bg$i.out" "$B_START"
  done
  for i in $(seq 1 "$B_SKIPPERS"); do
    call_worker "bs$i" "$OWNER_ID" "public.skip_series_date('$B_SERIES', '$B_DATE')" "$B_DIR/bs$i.out" "$B_START"
  done
  wait

  B_SPREAD=$(check_spread B "$((B_GENERATORS + B_SKIPPERS))") || B_FAIL=1
  check_workers_ok B "$B_DIR"/*.out || B_FAIL=1
  IFS='|' read -r B_SKIP_ROWS B_SESSION_ROWS B_DUPES < <(psql "$DB_URL" -At -F'|' <<SQL
select
  (select count(*) from public.series_skips where series_id = '$B_SERIES' and occurrence_date = '$B_DATE'),
  (select count(*) from public.sessions where series_id = '$B_SERIES' and occurrence_date = '$B_DATE'),
  (select count(*) from (select occurrence_date from public.sessions where series_id = '$B_SERIES'
                          group by occurrence_date having count(*) > 1) d);
SQL
  ) || true
  [ "$B_SKIP_ROWS" = 1 ] || { echo "FAIL: B expected a series_skips row for $B_DATE, got $B_SKIP_ROWS"; B_FAIL=1; }
  [ "$B_SESSION_ROWS" = 0 ] || { echo "FAIL: B expected no session on skipped $B_DATE, got $B_SESSION_ROWS"; B_FAIL=1; }
  [ "$B_DUPES" = 0 ] || { echo "FAIL: B found $B_DUPES duplicated occurrence dates"; B_FAIL=1; }
  if [ "$B_FAIL" = 0 ]; then
    echo "PASS: B $B_GENERATORS generators + $B_SKIPPERS skippers: skip row kept, no session on $B_DATE, barrier spread ${B_SPREAD}ms"
  else
    fail=1
  fi
fi

C_FAIL=0
C_MAX_SPREAD=0
for round in $(seq 1 "$C_ROUNDS"); do
  C_DIR="$TMPDIR/c$round"
  mkdir -p "$C_DIR"
  round_fail=0
  psql "$DB_URL" -v ON_ERROR_STOP=1 -q <<SQL
delete from public.sessions where series_id = '$C_SERIES';
delete from public.session_series where id = '$C_SERIES';
SQL
  create_series "$C_SERIES"
  C_START=$(psql "$DB_URL" -At -c "select extract(epoch from now() + interval '1 second')")
  call_worker owner "$OWNER_ID" "public.generate_series_now('$C_SERIES')" "$C_DIR/owner.out" "$C_START"
  call_worker cohost "$COHOST_ID" "public.generate_series_now('$C_SERIES')" "$C_DIR/cohost.out" "$C_START"
  wait

  C_SPREAD=$(check_spread "C round $round" 2) || round_fail=1
  if [ -n "${C_SPREAD:-}" ] && [ "$C_SPREAD" -gt "$C_MAX_SPREAD" ]; then C_MAX_SPREAD=$C_SPREAD; fi
  check_workers_ok "C round $round" "$C_DIR/owner.out" "$C_DIR/cohost.out" || round_fail=1
  C_SUM=$(sum_results "$C_DIR/owner.out" "$C_DIR/cohost.out")
  IFS='|' read -r C_ROWS C_DUPES C_HOST_ROWS < <(psql "$DB_URL" -At -F'|' <<SQL
select
  (select count(*) from public.sessions where series_id = '$C_SERIES'),
  (select count(*) from (select occurrence_date from public.sessions where series_id = '$C_SERIES'
                          group by occurrence_date having count(*) > 1) d),
  (select count(*) from public.session_hosts h join public.sessions s on s.id = h.session_id
    where s.series_id = '$C_SERIES');
SQL
  ) || true
  [ "$C_ROWS" = "$WINDOW" ] || { echo "FAIL: C round $round expected $WINDOW sessions, got $C_ROWS"; round_fail=1; }
  [ "$C_DUPES" = 0 ] || { echo "FAIL: C round $round found $C_DUPES duplicated occurrence dates"; round_fail=1; }
  [ "$C_SUM" = "$WINDOW" ] || { echo "FAIL: C round $round summed return values $C_SUM, expected $WINDOW"; round_fail=1; }
  [ "$C_HOST_ROWS" = "$((WINDOW * 2))" ] || { echo "FAIL: C round $round expected $((WINDOW * 2)) session_hosts rows, got $C_HOST_ROWS"; round_fail=1; }
  [ "$round_fail" = 0 ] || C_FAIL=1
done
if [ "$C_FAIL" = 0 ]; then
  echo "PASS: C $C_ROUNDS rounds, owner and cohost generating at once: $WINDOW sessions each round, no duplicates, max barrier spread ${C_MAX_SPREAD}ms"
else
  fail=1
fi

exit "$fail"
