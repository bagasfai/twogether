# Recurring Sessions (Session Series) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A host defines a weekly series once; a Postgres generator creates draft sessions 8 weeks ahead, from a daily cron and a "generate now" button.

**Architecture:** Typed tables `session_series`, `series_hosts`, `series_skips` plus `sessions.series_id` / `occurrence_date` with a unique key. One core generator function (row-locked per series, `insert ... on conflict do nothing`) is called by `generate_series_now` (host) and `generate_all_series` (cron, service role). Host operations are `security definer` RPCs; RLS and grants are the enforcement layer. Server Actions wrap the RPCs; a Vercel cron route calls the all-series entry point.

**Tech Stack:** Postgres/Supabase (pgTAP), Next.js App Router (breaking-change version), Server Actions, zod, Vitest, Playwright, Vercel cron.

**Spec:** `docs/superpowers/specs/2026-12-03-recurring-sessions-design.md` (approved 2026-12-03). Read it with this plan.

## Global Constraints

- No commits unless the user asks. There are no commit steps in this plan. Do not run the app (`next dev`, `next start`). Ask before adding any dependency (none are planned).
- No explanatory comments in code, including SQL and tests, unless asked. (The repo's older files have comments; do not copy that habit.)
- Next.js here has breaking changes. Before Tasks 7, 8, 9 read the matching guide in `node_modules/next/dist/docs/01-app/01-getting-started/` (`07-mutating-data.md`, `09-revalidating.md`, `15-route-handlers.md`, `03-layouts-and-pages.md`).
- Migrations: `20261203000001_session_series_schema.sql`, `20261203000002_series_generation.sql`, `20261203000003_series_host_rpcs.sql`, `20261203000004_delete_account_series_blocker.sql`. Nothing else is dated 20261203.
- pgTAP files are numbered after 066: 067 onward. Each file is one `begin; … rollback;` with `select plan(n)`, fixture UUIDs unique to the file (pattern of `066_session_hosts_client_guard.test.sql`).
- Run pgTAP with `rtk proxy npx supabase test db <file>` (rtk hides failure detail). Apply migrations to the local stack with `npx supabase db reset`.
- Regenerate types with `rtk proxy npx supabase gen types typescript --local 2>/dev/null > types/supabase.ts`.
- Window is 8 weeks: dates `<= today_jakarta + 56`. `today_jakarta` is `(now() at time zone 'Asia/Jakarta')::date`. Times are Asia/Jakarta wall-clock; `starts_at = (d + start_time) at time zone 'Asia/Jakarta'`.
- Generated sessions: `status = draft`, `registration_state = closed`, `created_by` = series owner.
- Every `security definer` function: `set search_path = public, pg_temp`; `revoke execute … from public, anon`; grant only the roles the spec names. Every RPC authorizes (`JB004` unauthenticated, `JB008` unknown, `JB007` not allowed) before taking a lock, and starts with the `read committed` guard (`JB006`) like `adjust_session_capacity`.
- Error codes (the builder fixes these here): `JB032` account owns a non-stopped series (`delete_account`); `JB033` series not active for the requested action (stopped, or paused where active is needed); `JB034` published week cannot be skipped (use cancel); `JB035` new owner is not a co-host, or the owner cannot be removed; `JB036` user does not hold the `host` or `admin` role. `lib/errors/rpc.ts` maps JB032 → `account_owns_series`, JB033–JB035 → `invalid_state`, JB036 → `validation`.
- Out of scope (Future): auto-publish, new-session email, biweekly or monthly, "edit this and following", overnight sessions, changing weekday or kind, client delete of a series.

## Decisions to confirm (where the spec is silent or inconsistent)

1. `generate_all_series()` returns `(series int, created int, failed int)` instead of a bare `int`, because the spec says the cron response counts failures but also shows `{ series, created }`. The route returns `{ series, created, failed }`.
2. The generator copies into `session_hosts` only co-hosts who currently hold `host` or `admin`. `is_session_host` does not check role, so copying a since-demoted member would hand them edit rights on new sessions.
3. An occurrence dated today whose `start_time` has already passed is generated (the spec says `d >= today`). It is a draft; `publish_series_drafts` skips it as past.

## Review Focus

Failure modes the spec implies but no spec test names. Each is pinned by a test in the owning task.

1. Occurrence dated today with a start time already past: generated as a draft, not published by bulk publish (Task 2 `070`, Task 3 `071`).
2. Demoted co-host: the generator does not copy a co-host who no longer holds `host`/`admin` (Task 2 `070`).
3. Skip racing generation: `skip_series_date` and the generator serialize on the series row, so a skipped date is never recreated (Task 2 concurrency script, scenario B).
4. Jakarta date differs from UTC date (17:00–24:00 UTC): window and "today" use the Jakarta date (Task 2 `070`, expected values computed with the Jakarta expression, never `current_date`).
5. Editing a series loads `time` columns as `HH:mm:ss`: the form value must normalize to `HH:mm` and `seriesSchema` must accept only `HH:mm` (Task 6 `series-validation.test.ts`, Task 9 form).

## File Structure

| File | Responsibility |
|---|---|
| `supabase/migrations/20261203000001_session_series_schema.sql` | enum, three tables, `sessions` columns, guards, helpers, RLS, grants |
| `supabase/migrations/20261203000002_series_generation.sql` | `series_generate_core`, `generate_series_now`, `generate_all_series` |
| `supabase/migrations/20261203000003_series_host_rpcs.sql` | publish, skip/unskip, apply template, status, stop, co-host, transfer RPCs |
| `supabase/migrations/20261203000004_delete_account_series_blocker.sql` | `delete_account` with JB032 |
| `supabase/tests/067`–`072` | pgTAP, listed per task |
| `scripts/test-concurrent-series-generation.sh` | barrier-based concurrency test |
| `lib/validation/session-fields.ts` (new) | validators shared by `sessionSchema` and `seriesSchema` |
| `lib/validation/series.ts` (new) | `seriesSchema`, `seriesIdSchema`, date and skip schemas |
| `lib/actions/series.ts` (new) | Server Actions |
| `lib/dal/series.ts` (new) | `listSeries`, `getSeries`, `listSeriesOccurrences` |
| `app/api/cron/series/route.ts` (new), `vercel.json` | cron |
| `app/(app)/series/**`, `components/series/**` | UI |
| `lib/dal/account-export.ts`, `lib/errors/rpc.ts`, `components/profile/delete-account-dialog.tsx` | export and deletion changes |

---

### Task 1: Schema migration, RLS, grants, guards

**Files:**
- Create: `supabase/tests/067_series_schema.test.sql`, `supabase/tests/068_series_rls.test.sql`, `supabase/tests/069_series_grant_surface_negatives.test.sql`
- Create: `supabase/migrations/20261203000001_session_series_schema.sql`

**Interfaces:**
- Produces: enum `public.series_status ('active','paused','stopped')`; tables `session_series`, `series_hosts (series_id, user_id, role, added_at)`, `series_skips (series_id, occurrence_date, created_by, created_at)`; `sessions.series_id uuid`, `sessions.occurrence_date date`; `public.is_series_host(uuid) returns boolean`, `public.is_series_owner(uuid) returns boolean` (both include `is_admin()`).

- [ ] **Step 1: Write `067_series_schema.test.sql` (fixtures: owner host, cohost host, member, admin; one series as owner via `insert`).** Test names and assertions:
  - `series_defaults`: new row has `status = 'active'`, `weekday = extract(isodow from first_date)`.
  - `series_owner_row_trigger`: `series_hosts` holds exactly one `owner` row for `created_by` after insert.
  - `series_end_before_start_rejected` (`end_time <= start_time`, `23514`); `series_ends_on_before_first_date_rejected`; `series_first_date_in_past_rejected` (insert trigger, compares with the Jakarta today); `series_drilling_shape_rejected`; `series_open_play_surcharge_rejected`; `series_negative_price_rejected`.
  - `series_cohost_must_be_host_or_admin`: inserting a `series_hosts` row for a `member` raises `JB036`.
  - `session_series_pair_check`: `sessions` row with `series_id` set and `occurrence_date` null is rejected; both null is fine.
  - `session_series_unique_key`: two sessions with the same `(series_id, occurrence_date)` → `23505`; two with `series_id` null are fine.
  - `session_delete_writes_skip`: deleting a series session inserts a `series_skips` row; deleting a normal session writes none; a second delete of the same date does not error (`on conflict do nothing`).
  - `series_restrict_delete`: `delete from session_series` while sessions reference it → `23503`.
  - `series_updated_at`: update bumps `updated_at`.
- [ ] **Step 2: Write `068_series_rls.test.sql` (the RLS matrix).** Roles: visitor (anon), member, cohost, owner, outsider host, admin. For each of `session_series`, `series_hosts`, `series_skips` assert per role, with `set local role` and `request.jwt.claims`:
  - select: anon sees 0 rows; member 0; outsider host 0; cohost, owner, admin see the series.
  - insert on `session_series`: member refused (`42501`); host with `created_by = auth.uid()` allowed; host with another `created_by` refused; anon refused.
  - update template column: owner and admin allowed; cohost updates 0 rows (RLS filters; assert row unchanged); outsider 0 rows.
  - update `status`, `first_date`, `kind`, `created_by`, `last_error`, `stopped_at`: refused with `42501` for owner and admin (column grant).
  - delete on all three tables refused for owner and admin; insert/update on `series_hosts` and `series_skips` refused for owner and admin.
- [ ] **Step 3: Write `069_series_grant_surface_negatives.test.sql`** with the catalog checks pattern of `022_grant_surface_negatives.test.sql`:
  - `has_table_privilege('anon', t, 'select|insert|update|delete')` false for all three tables.
  - `authenticated` has no `INSERT`/`UPDATE`/`DELETE` on `series_hosts` and `series_skips`, no `DELETE` on `session_series`.
  - `has_column_privilege('authenticated','public.session_series', c, 'UPDATE')` is true for each column in the spec's template list and false for `status, first_date, kind, created_by, weekday, last_error, last_error_at, stopped_at, created_at, updated_at, id`; `INSERT` false for `status, last_error, last_error_at, stopped_at, id`.
  - `has_function_privilege` negatives: `is_series_host` and `is_series_owner` executable by `authenticated` and `anon`, not by `public` (mirror `is_session_host`).
  - Column guard (behavioural, as `authenticated` owner): `insert into sessions (..., series_id, occurrence_date)` raises; `update sessions set series_id = …` raises; `update sessions set occurrence_date = …` raises; a plain update of `title` on a series session still works. As the superuser (`reset role`), the same insert works (proves the `current_user in ('authenticated','anon')` check does not block `security definer` callers; Task 2 adds the generator-level proof).
- [ ] **Step 4: Run the three files; expect FAIL (relations and columns missing).**
- [ ] **Step 5: Write the migration.** One decision per item, as the spec's Schema and RLS sections:
  - `create type public.series_status`; `create table public.session_series` with the columns, types and the same CHECKs as `sessions` (copy constraint bodies from `20260911000003_sessions.sql`, `20260917000005_session_price.sql`, `20261028000001_drilling_schema.sql`); `weekday smallint generated always as (extract(isodow from first_date)::smallint) stored`; `check (end_time > start_time)`; `check (ends_on is null or ends_on >= first_date)`; `created_by uuid references profiles on delete set null`; `set_updated_at` trigger.
  - `before insert` trigger function `series_guard_insert()` raising `23514` when `first_date < (now() at time zone 'Asia/Jakarta')::date`.
  - `series_hosts` (pk `(series_id, user_id)`, `user_id` cascade, `series_id` cascade, role `session_host_role`), index on `user_id`; `series_add_owner` trigger (security definer, shape of `add_session_owner`); `series_guard_cohost_role()` before insert raising `JB036` when the profile role is not `host`/`admin`.
  - `series_skips` as spec; `sessions` columns, pair CHECK `sessions_series_pair`, unique index `sessions_series_occurrence_key`, `series_id` `on delete restrict`.
  - `sessions_series_skip_on_delete()` (security definer, `before delete`, `when (old.series_id is not null)`) inserting the skip with `created_by = auth.uid()` and `on conflict do nothing`.
  - `sessions_guard_series_columns()` before insert or update: raise `42501` when `current_user in ('authenticated','anon')` and (`series_id` or `occurrence_date` is set on insert, or changed on update).
  - `is_series_host`, `is_series_owner` shaped like `is_session_host` / `is_session_owner` over `series_hosts`.
  - `enable row level security` on the three tables; `revoke all … from anon, authenticated`; grants and policies exactly per the spec's RLS table, with column-level `grant insert (title, description, location, location_url, first_date, start_time, end_time, ends_on, price, kind, premium_surcharge_idr, coach_count, seats_per_coach, court_count, max_participants, waitlist_capacity, created_by)` and `grant update (<the 14 template columns>)`; `grant select` on the other two tables.
- [ ] **Step 6: Reset the local DB and run 067, 068, 069.** Expected: all PASS. Run `rtk proxy npx supabase test db` once; expect no regression in files 003, 008, 022, 057 (they count `sessions` columns, grants and policies).

---

### Task 2: Generator functions

**Files:**
- Create: `supabase/tests/070_series_generation.test.sql`, `scripts/test-concurrent-series-generation.sh`
- Create: `supabase/migrations/20261203000002_series_generation.sql`

**Interfaces:**
- Consumes: Task 1 tables and helpers.
- Produces: `public.series_generate_core(p_series_id uuid) returns int` (created count; no authorization; executable by no client role); `public.generate_series_now(p_series_id uuid) returns int` (authenticated); `public.generate_all_series() returns table (series int, created int, failed int)` (`service_role` only).

- [ ] **Step 1: Write `070_series_generation.test.sql`.** Fixtures: owner host, cohost host, a cohost-then-demoted host, member, admin, outsider host; series S1 weekly open play, `first_date` = Jakarta today + 1, `start_time 08:00`, `end_time 10:00`, `court_count 3`, `price 50000`. Assertions (expected dates computed with `(now() at time zone 'Asia/Jakarta')::date`, never `current_date`):
  - `generate_creates_window`: as owner, `generate_series_now(S1)` returns 8 and the series has 8 sessions on `first_date + 7k` for k=0..7 where each date is `<= today_jakarta + 56`.
  - `generate_idempotent`: a second call returns 0 and the row count is unchanged.
  - `generated_session_shape`: all rows `status = 'draft'`, `registration_state = 'closed'`, `created_by` = owner, price/capacity/waitlist/location copied, `series_id` and `occurrence_date` set.
  - `generated_timezone`: `starts_at` of an 08:00 occurrence equals `occurrence_date + time '01:00'` at UTC; `ends_at` is 03:00 UTC.
  - `generated_hosts`: each session has the owner as `owner` and the cohost as `cohost`; the demoted co-host (role set to `member` after being added) has no `session_hosts` row on newly generated sessions (Review Focus 2).
  - `generated_courts`: each session has courts numbered 1..3.
  - `no_past_dates`: a series with `first_date` today (insert it as the superuser with `first_date` today, since creation allows today) generates its first occurrence today; no date earlier than today exists (Review Focus 1: today's occurrence is generated even when `start_time` is earlier than now; set `start_time` to `00:00`/`end_time 01:00` and assert it exists as a draft).
  - `ends_on_respected`: `ends_on = first_date + 14` yields 3 sessions; `ends_on = first_date` yields 1.
  - `skip_respected`: a `series_skips` row for `first_date + 7` leaves that date out.
  - `drilling_series`: a drilling series (coaches 2, seats 4, `max_participants 8`, `court_count 2`) generates sessions that satisfy `sessions_drilling_shape` and 2 courts.
  - `window_rolls`: moving the clock is not possible; instead set `first_date` back 3 weeks (superuser) and assert the first generated date is today-or-later and the count is the in-window count only.
  - `not_active_returns_zero`: `paused` and `stopped` series return 0 and create nothing.
  - `owner_not_host_autopauses`: owner demoted to `member` → core returns 0, series `status = 'paused'`, `last_error` not null, `last_error_at` not null, via `generate_all_series()` as `service_role` (`failed = 1`); series with no `series_hosts` owner row (delete it as superuser) does the same.
  - `generate_all_isolates_failures`: two active series, one with a demoted owner; `generate_all_series()` returns `series = 2, created = <good series count>, failed = 1` and the good series still generated.
  - Authorization matrix for `generate_series_now`: anon → `JB004`; unknown id → `JB008`; member, outsider host → `JB007`; cohost, owner, admin succeed.
  - `generate_series_now_requires_active`: paused series as owner → `JB033`.
  - `isolation_guard`: `generate_series_now` under `repeatable read` raises `JB006` (put in `070a_series_generation_isolation.test.sql`, pattern of `010a_registration_isolation.test.sql`).
  - Grant surface: `series_generate_core` not executable by `public`, `anon`, `authenticated`; `generate_all_series` not executable by `authenticated`, `anon`; executable by `service_role`; `generate_series_now` not executable by `anon`.
  - `generator_bypasses_column_guard`: the generated rows carry `series_id` although the caller is `authenticated` (proves the guard passes `security definer`).
- [ ] **Step 2: Write `scripts/test-concurrent-series-generation.sh`** on the shape of `scripts/test-concurrent-registration.sh` (DB_URL from `supabase status`, project guard on `to_regproc('public.generate_series_now')`, cleanup trap, `_race_arrivals` table, `pg_sleep_until` barrier, spread-threshold assertion, per-worker exit classification). Scenarios:
  - A: 20 workers call `generate_series_now` for one series as the owner after the barrier. Expected: exactly the window count of sessions, no duplicate `(series_id, occurrence_date)`, every worker exits 0, summed return values equal the window count.
  - B: 10 workers call `generate_series_now` while 10 call `skip_series_date` for a not-yet-generated date. Expected afterwards: a `series_skips` row exists for that date and no session exists for it (Review Focus 3). This scenario runs after Task 3 adds `skip_series_date`; the script skips B with a `SKIP:` line when `to_regproc('public.skip_series_date')` is null.
  - C: two hosts (owner and cohost) call `generate_series_now` on the same series at once: still no duplicates.
- [ ] **Step 3: Run 070 and 070a; expect FAIL (functions missing).**
- [ ] **Step 4: Write the migration.**
  - `series_generate_core(p_series_id uuid) returns int`, `security definer`: `select … for update` on the series; not `active` → 0; locate the owner in `series_hosts` and check the profile role, otherwise set `status = 'paused'`, `last_error`, `last_error_at`, return 0; build dates with `generate_series(first_date, today_jakarta + 56, interval '7 days')` filtered `>= today_jakarta`, `<= ends_on`, excluding `series_skips`; `insert into sessions … on conflict (series_id, occurrence_date) do nothing returning id`; for the returned ids insert owner-copy co-hosts that currently hold `host`/`admin` into `session_hosts` (`on conflict do nothing`) and `court_count` courts. `revoke execute … from public, anon, authenticated`.
  - `generate_series_now(p_series_id uuid) returns int`: `JB006` guard, `JB004`, `JB008`, `JB007` via `is_series_host`, then `JB033` when not active, then the core. Grant to `authenticated`.
  - `generate_all_series() returns table (series int, created int, failed int)`: loops `status = 'active'` ids in `id` order; each iteration in a `begin … exception when others` block; a core call that returns 0 and left the series `paused` counts as failed. Grant to `service_role` only, revoke from `public, anon, authenticated`.
- [ ] **Step 5: Reset DB; run 070, 070a; expect PASS.**
- [ ] **Step 6: Run `bash scripts/test-concurrent-series-generation.sh` on the local stack.** Expected: `PASS` for A and C, `SKIP` for B until Task 3.

---

### Task 3: Host RPCs

**Files:**
- Create: `supabase/tests/071_series_host_rpcs.test.sql`, `supabase/tests/072_series_membership_rpcs.test.sql`
- Create: `supabase/migrations/20261203000003_series_host_rpcs.sql`

**Interfaces:**
- Consumes: Task 2 core. Every RPC takes `select … from session_series where id = … for update` after authorizing, so it serializes with the generator.
- Produces (all `authenticated`, `security definer`):
  - `publish_series_drafts(p_series_id uuid, p_through date default null) returns table (published int, skipped int)`
  - `skip_series_date(p_series_id uuid, p_date date) returns void`; `unskip_series_date(p_series_id uuid, p_date date) returns void`
  - `apply_series_template(p_series_id uuid) returns table (updated int, skipped int)`
  - `set_series_status(p_series_id uuid, p_status public.series_status) returns void` (only `active` or `paused`)
  - `stop_series(p_series_id uuid) returns table (deleted int, kept int)`
  - `add_series_cohost(p_series_id uuid, p_user_id uuid) returns void`; `remove_series_cohost(p_series_id uuid, p_user_id uuid) returns void`
  - `transfer_series_ownership(p_series_id uuid, p_new_owner uuid) returns void`

- [ ] **Step 1: Write `071_series_host_rpcs.test.sql`** (publish, skip, apply, status, stop). For every RPC, assert the authorization matrix: anon `JB004`; unknown series `JB008`; member and outsider host `JB007`; allowed callers succeed (any series host for publish/skip/unskip/apply; owner or admin for status/stop; a cohost gets `JB007` on status/stop). Plus:
  - `publish_marks_scheduled_open`: draft future sessions become `scheduled`/`open`; returns published and skipped counts.
  - `publish_skips_past`: a draft whose `starts_at` is in the past stays draft and is counted in `skipped` (Review Focus 1).
  - `publish_through_date`: `p_through` limits to dates `<=` it.
  - `publish_leaves_non_drafts`: a `cancelled` series session is untouched.
  - `skip_deletes_draft_and_records`: draft for the date is deleted, a skip row exists, `generate_series_now` does not recreate it.
  - `skip_future_ungenerated_date`: a date with no session just gets the record.
  - `skip_published_refused`: a `scheduled` session on the date raises `JB034`.
  - `skip_date_not_on_pattern`: a date that is not `first_date + 7k`, or is before `first_date` or after `ends_on`, raises `22023` (`invalid_parameter_value`); assert `throws_ok(..., '22023')`.
  - `unskip_removes_record_only`: record gone, no session created by the RPC itself.
  - `apply_rewrites_drafts_only`: after changing the template, draft sessions with no participants get new title, price, capacity, waitlist, location, `starts_at`/`ends_at` and courts reconciled to the new `court_count`; a draft with a participant row is counted in `skipped` and unchanged; `scheduled` and `cancelled` sessions are unchanged; sessions' `series_id` and `occurrence_date` unchanged.
  - `apply_drilling_series`: capacity and courts follow coaches (shape CHECK holds).
  - `status_pause_resume`: pause then resume works and clears `last_error`/`last_error_at`; setting `stopped` through it raises `22023`; a stopped series raises `JB033`.
  - `stop_deletes_empty_drafts`: draft sessions without participants are deleted (the delete trigger writes skips, which is harmless); drafts with participants stay and are counted in `kept`; `scheduled` untouched; series `status = 'stopped'`, `stopped_at` set; stopping twice raises `JB033`.
  - `generate_after_stop_is_refused`: `generate_series_now` → `JB033`.
- [ ] **Step 2: Write `072_series_membership_rpcs.test.sql`** (co-hosts, transfer, sync):
  - Authorization matrix for the three RPCs as above (owner and admin allowed; cohost, member, outsider, anon refused with the same codes).
  - `add_cohost`: inserts the `series_hosts` row and the user's `session_hosts` rows on the series' `draft` and `scheduled` sessions only, not on `live`, `completed`, `cancelled`; a `member` target raises `JB036`; adding an existing co-host is a no-op.
  - `remove_cohost`: deletes `series_hosts` and the user's `session_hosts` rows on `draft`/`scheduled` sessions; `live`/`completed`/`cancelled` rows are kept; removing the owner raises `JB035`; removing a non-member is a no-op.
  - `transfer_ownership`: new owner must be a co-host (`JB035` otherwise); roles swap in `series_hosts` and in `session_hosts` on `draft`/`scheduled` sessions; `live`/`completed`/`cancelled` keep the old rows; `session_series.created_by` stays as the creator; the old owner stays as co-host; afterwards generated sessions have the new owner's `created_by`.
  - `transfer_to_self_refused`: new owner equal to current owner raises `JB035`.
  - `stopped_series_refused`: all three raise `JB033` on a stopped series.
  - `grant_surface`: each RPC executable by `authenticated`, not by `anon` or `public`.
- [ ] **Step 3: Run 071 and 072; expect FAIL.**
- [ ] **Step 4: Write the migration** with the signatures above. Shared private helper `series_require_host(p_series_id uuid)` and `series_require_owner(p_series_id uuid)` (not client-executable) holding the JB004/JB008/JB007 order, so each RPC repeats no authorization code. `apply_series_template` rewrites `title, description, location, location_url, price, premium_surcharge_idr, coach_count, seats_per_coach, court_count, max_participants, waitlist_capacity, starts_at, ends_at` and reconciles courts (insert missing, delete the highest-numbered extras, only on drafts with no participants and no matches, so `guard_court_delete` cannot fire). `stop_series` deletes eligible drafts with a single statement.
- [ ] **Step 5: Reset DB; run 071, 072; expect PASS.** Re-run `scripts/test-concurrent-series-generation.sh`; expect scenario B to now run and PASS.

---

### Task 4: `delete_account` JB032 migration

**Files:**
- Modify: `supabase/tests/064_delete_account.test.sql` (extend; bump `plan(58)` by the number of added assertions)
- Create: `supabase/migrations/20261203000004_delete_account_series_blocker.sql`

**Interfaces:**
- Consumes: `session_series`, `series_hosts`.
- Produces: `delete_account(p_user_id uuid) returns text[]` unchanged except for JB032.

- [ ] **Step 1: Extend `064_delete_account.test.sql`** with fixtures `session_series` rows (superuser insert) owned by existing users, placed so existing assertions are unaffected (use users and ids not already owned by sessions in that file, adding two new users 15 and 16 to `generate_series(1, 14)` → `16`). Assertions:
  - `delete_blocked_active_series_owner`: owner of an `active` series → `JB032`, nothing changed (profile, series, session_hosts intact).
  - `delete_blocked_paused_series_owner`: `paused` → `JB032`.
  - `delete_allowed_after_stop`: after `status = 'stopped'` the same call succeeds; afterwards `session_series.created_by` is null and the owner's `series_hosts` row is gone.
  - `delete_allowed_series_cohost`: a co-host of an active series deletes fine and their `series_hosts` row is gone, the series still has its owner.
  - `admin_delete_hits_same_blocker`: an admin deleting the series owner gets `JB032`; after stop it succeeds.
  - `jb032_before_other_changes`: with an active series and an upcoming registration, the registration stays confirmed (the blocker raises before any change).
- [ ] **Step 2: Run 064; expect the new assertions FAIL, old ones PASS.**
- [ ] **Step 3: Write the migration.** Copy the complete `create or replace function public.delete_account` from `20261202000002_delete_account_rpc.sql` (header comment excluded, per the no-comments rule; the grants at the bottom included), and add after the JB028 block only: `if exists (select 1 from public.session_series s join public.series_hosts h on h.series_id = s.id where h.user_id = p_user_id and h.role = 'owner' and s.status <> 'stopped') then raise exception 'account owns a series' using errcode = 'JB032'; end if;`. Diff the new function against the old one; only that block may differ.
- [ ] **Step 4: Reset DB; run 064; expect PASS.**

---

### Task 5: Regenerate types

**Files:**
- Modify: `types/supabase.ts`

- [ ] **Step 1:** `rtk proxy npx supabase gen types typescript --local 2>/dev/null > types/supabase.ts`
- [ ] **Step 2:** `git diff --stat types/supabase.ts` shows additions only for `session_series`, `series_hosts`, `series_skips`, `series_status`, the two `sessions` columns, and the new functions. Expect no blank-line loss or CLI noise at the end of the file.
- [ ] **Step 3:** `npx next typegen && npx tsc --noEmit`. Expected: 0 errors.

---

### Task 6: zod schema and shared validators

**Files:**
- Create: `lib/validation/session-fields.ts`, `lib/validation/series.ts`, `tests/unit/series-validation.test.ts`
- Modify: `lib/validation/session.ts` (import the shared validators; export list unchanged)
- Test: `tests/unit/validation.test.ts`, `tests/unit/drilling-validation.test.ts` (must pass unchanged)

**Interfaces:**
- Produces from `session-fields.ts` (moved verbatim from `session.ts`): `optionalText`, `optionalUrl`, `optionalPrice`, `optionalCount(max: number)`, `titleField`, `locationField`, `kindField`, `premiumSurchargeField`, `courtCountField`, `maxParticipantsField`, `waitlistCapacityField`, and `applyDrillingRules(value, ctx)` (the `superRefine` body, keyed on `kind`, `coachCount`, `seatsPerCoach`, `maxParticipants`, `courtCount`, `premiumSurchargeIdr`).
- Produces from `series.ts`: `seriesSchema`, `type SeriesInput`, `seriesIdSchema = z.object({ id: z.uuid() })`, `seriesDateSchema = z.object({ id: z.uuid(), date: z.iso.date() })`, `seriesCohostSchema = z.object({ id: z.uuid(), userId: z.uuid() })`, `seriesPublishSchema = z.object({ id: z.uuid(), through: z.iso.date().nullable() })`.
- `seriesSchema` fields: the shared validators plus `startTime`, `endTime` (`/^([01]\d|2[0-3]):[0-5]\d$/`), `firstDate` (`z.iso.date()`), `endsOn` (`z.iso.date().nullable()`, blank to `null`); refine `endTime > startTime` (path `endTime`), `endsOn >= firstDate` (path `endsOn`).

- [ ] **Step 1: Write `tests/unit/series-validation.test.ts`.** Assertions:
  - valid open-play input parses; `startTime: "8:00"`, `"24:00"`, `"08:00:00"` are rejected (Review Focus 5); `endTime: "08:00"` with `startTime: "08:00"` rejected on `endTime`.
  - `endsOn` earlier than `firstDate` rejected; `endsOn: ""` becomes `null`; re-parsing the output of a parse succeeds (idempotent, like `sessionSchema`).
  - drilling: `maxParticipants` must equal `coachCount * seatsPerCoach`; `courtCount` must equal `coachCount`; open play with a surcharge rejected (same messages as `sessionSchema`).
  - `seriesSchema` has no `status`, `registrationState`, `startsAt` or `endsAt` keys (`Object.keys(seriesSchema.shape)` for the underlying object, so build the object schema as a named `const seriesBase` and export `seriesSchema = seriesBase.refine(...).superRefine(...)`).
  - Parity: for a table of 6 `sessionSchema` inputs (valid and invalid), the pre-extraction results were recorded in the test as literals; assert `sessionSchema.safeParse` still gives the same `success` and issue paths.
- [ ] **Step 2: Run `npx vitest run tests/unit/series-validation.test.ts tests/unit/validation.test.ts tests/unit/drilling-validation.test.ts`; expect the new file FAIL, the old two PASS.**
- [ ] **Step 3: Extract.** Move the listed validators into `session-fields.ts` with identical definitions; make `session.ts` import them. `sessionSchema`, `SessionInput`, `sessionIdSchema`, `isZonedInstant` keep their names and behaviour.
- [ ] **Step 4: Write `series.ts`** as specified in Interfaces.
- [ ] **Step 5: Run the same three files, then `npm run test:unit`; expect all PASS.**

---

### Task 7: Server Actions

**Files:**
- Create: `lib/actions/series.ts`, `lib/dal/series.ts`, `tests/unit/series-actions.test.ts`
- Modify: `lib/errors/rpc.ts` (JB032–JB036 comments, `RPC_CODE_MAP`, `MESSAGES` for `account_owns_series`), `tests/unit/rpc-errors.test.ts`
- Read first: `node_modules/next/dist/docs/01-app/01-getting-started/07-mutating-data.md`, `09-revalidating.md`

**Interfaces:**
- Consumes: `seriesSchema`, id/date/cohost/publish schemas, `ActionResult`, `fail`, `failFromRpc`, `failFromZod`, `ok`.
- Produces (all `Promise<ActionResult<…>>`):
  - `createSeries(input: SeriesInput): ActionResult<{ id: string }>`; `updateSeries(id: string, input: SeriesInput): ActionResult<null>`
  - `setSeriesStatus(id: string, status: "active" | "paused")`, `stopSeries(id)`, `generateSeriesNow(id): ActionResult<{ created: number }>`
  - `publishSeriesDrafts(id, through: string | null): ActionResult<{ published: number; skipped: number }>`
  - `skipSeriesDate(id, date)`, `unskipSeriesDate(id, date)` (the latter calls `unskip_series_date` then `generate_series_now`), `applySeriesTemplate(id): ActionResult<{ updated: number; skipped: number }>`
  - `addSeriesCohost(id, userId)`, `removeSeriesCohost(id, userId)`, `transferSeriesOwnership(id, newOwnerId)`
- DAL (`import "server-only"`, user-scoped client): `listSeries(): SeriesSummary[]`, `getSeries(id): SeriesDetail | null`, `listSeriesOccurrences(id): SeriesOccurrence[]` (one query: sessions of the series from today, joined with skips; shape `{ date: string; sessionId: string | null; status: SessionStatus | null; skipped: boolean }`), `listSeriesHosts(id)`.
- `lib/errors/rpc.ts`: add `JB032: "account_owns_series"`, `JB033`–`JB035: "invalid_state"`, `JB036: "validation"`; message for `account_owns_series`: "You own a recurring series. Stop it or transfer it to a co-host before deleting your account."

- [ ] **Step 1: Write `tests/unit/series-actions.test.ts`** with the mocking pattern of `tests/unit/delete-account-action.test.ts` (`vi.mock("server-only")`, mocked `createClient`, `getCurrentUser`, `revalidatePath`). Assertions:
  - Each action returns `not_authenticated` without a user, `validation` with `fieldErrors` for bad input (before any Supabase call; assert the client was not touched).
  - `createSeries` inserts into `session_series` with snake_case columns, `created_by = user.id`, drilling-derived `court_count` and `max_participants` (same derivation as `createSession`), then calls `generate_series_now` with `{ p_series_id: id }` and returns `{ id }`. When the insert fails with `42501` it returns `not_authorized` and does not call the RPC. When the RPC fails after the insert, the action still returns `ok({ id })` (the host sees an empty series and can click Generate).
  - `updateSeries` sends only the 14 template columns (assert the payload keys equal that set, no `status`, `first_date`, `kind`); a drilling series derives capacity; `42501` → `not_authorized`.
  - Each RPC action passes the exact RPC name and params, maps an RPC error via `failFromRpc` (e.g. `JB034` → `invalid_state`).
  - Revalidation: `publishSeriesDrafts` revalidates `/dashboard`, `/series/<id>` and every path from `publicSessionRevalidationPaths()`; the other actions revalidate `/series` and `/series/<id>` only and never call public paths.
- [ ] **Step 2: Extend `tests/unit/rpc-errors.test.ts`** for JB032–JB036 (code → `AppErrorCode` and message).
- [ ] **Step 3: Run both files; expect FAIL.**
- [ ] **Step 4: Implement** `lib/errors/rpc.ts`, `lib/dal/series.ts`, `lib/actions/series.ts` (`"use server"`, no non-action exports, `Not exported` helpers as in `lib/actions/account.ts`). Times from the DB (`HH:mm:ss`) are normalized to `HH:mm` in the DAL (`slice(0, 5)`), so forms and the schema see one format.
- [ ] **Step 5: Run `npx vitest run tests/unit/series-actions.test.ts tests/unit/rpc-errors.test.ts`; expect PASS.** Then `npx tsc --noEmit`.

---

### Task 8: Cron route and `vercel.json`

**Files:**
- Create: `app/api/cron/series/route.ts`, `tests/unit/cron-series-route.test.ts`
- Modify: `vercel.json`, `proxy.ts` only if `isProtected` needs the new path (check how `cron-email-route.test.ts` asserts it)
- Read first: `node_modules/next/dist/docs/01-app/01-getting-started/15-route-handlers.md`

**Interfaces:**
- Consumes: `generate_all_series()` via `createServiceClient().rpc`.
- Produces: `GET(request: Request): Promise<Response>`; `export const maxDuration = 300`. Responses: `401 { error: "unauthorized" }`; `200 { series, created, failed }`; `500 { error: "generation_failed" }` when the RPC errors, so Vercel shows the run as failed.

- [ ] **Step 1: Write `tests/unit/cron-series-route.test.ts`** on the pattern of `cron-email-route.test.ts`: `maxDuration` is 300; no `CRON_SECRET` env → 401 even with a header; wrong bearer → 401 and the RPC is not called; correct bearer → RPC `generate_all_series` called once with no arguments and the body equals the RPC row; a bearer of different length does not throw (`timingSafeEqual` guard); RPC error → 500 and `console.error` called; the route does not call `drainEmailOutbox`; the path is not public in `isProtected` the same way `/api/cron/email` is.
- [ ] **Step 2: Run it; expect FAIL.**
- [ ] **Step 3: Implement** the route by copying `isAuthorized` from `app/api/cron/email/route.ts`'s approach. Add `{ "path": "/api/cron/series", "schedule": "30 11 * * *" }` to the `crons` array of `vercel.json`, keeping the `git` block untouched.
- [ ] **Step 4: Run the test; expect PASS.** Validate `vercel.json` parses: `node -e "JSON.parse(require('fs').readFileSync('vercel.json','utf8'))"`.

---

### Task 9: `/series` UI

**Files:**
- Create: `app/(app)/series/page.tsx`, `app/(app)/series/loading.tsx`, `app/(app)/series/new/page.tsx`, `app/(app)/series/[id]/page.tsx`, `app/(app)/series/[id]/loading.tsx`
- Create: `components/series/series-form.tsx`, `components/series/series-list.tsx`, `components/series/occurrence-table.tsx`, `components/series/series-actions.tsx`, `components/series/cohost-panel.tsx`
- Modify: `app/(app)/sessions/[id]/manage/page.tsx` (series badge), `lib/dal/sessions.ts` (`getHostSession` also returns `seriesId`, and the series `title`), `app/(app)/dashboard/page.tsx` (link), `lib/nav/app-nav-items.ts` (host-only `Series` item) and `tests/unit/app-nav-items.test.ts`, `tests/unit/active-href.test.ts` if affected
- Read first: `node_modules/next/dist/docs/01-app/01-getting-started/03-layouts-and-pages.md`; read `app/(app)/sessions/new/page.tsx`, `components/sessions/session-form.tsx`, `components/sessions/session-actions-menu.tsx`, `components/sessions/confirm-action-button.tsx`, `components/sessions/hosted-sessions-list.tsx` and copy their composition.

**Interfaces:**
- Consumes: Task 7 actions and DAL; `requireHost(path)`; `PageTitle`, `Badge`, existing shadcn primitives.
- Produces: `SeriesForm({ mode: "create" } | { mode: "edit"; series: SeriesDetail; canEditTemplate: boolean })`; `OccurrenceTable({ seriesId, occurrences, canManage })`; `SeriesActions({ series, isOwner })`; `CohostPanel({ seriesId, hosts, isOwner })`.

- [ ] **Step 1: Write the nav test first.** Extend `tests/unit/app-nav-items.test.ts`: `Series` (`/series`) appears for hosts and admins, not for members. Run; expect FAIL.
- [ ] **Step 2: Implement `/series` (list)** via `requireHost("/series")` and `listSeries()`; columns: title, weekday, time range, status badge, `last_error` when set, next draft date; empty state links to `/series/new`.
- [ ] **Step 3: Implement `/series/new`** with `SeriesForm` (react-hook-form + `seriesSchema`, same field components and layout as `SessionForm`; no status or registration fields; `firstDate` and `kind` editable only here). On success route to `/series/<id>`.
- [ ] **Step 4: Implement `/series/[id]`:** template form (disabled and read-only unless `isOwner` or admin; the edit form never shows `firstDate`/`kind` inputs, only their values), `OccurrenceTable` (date, session status, Skip/Unskip, link to `/sessions/<id>/manage`; published weeks show "Cancel from the session page" instead of Skip), buttons "Generate now", "Publish drafts" (optional through date), "Apply template to drafts" (confirm dialog says hand edits on drafts are overwritten), pause/resume and stop (owner/admin, stop in a confirm dialog), `CohostPanel` (add by selecting from hosts and admins, remove, transfer). Gate with `requireHost` and `notFound()` when `getSeries` returns null. Surface `last_error` as a banner with the text of the error.
- [ ] **Step 3b: Session badge and dashboard link:** manage page shows a `Badge` linking to `/series/<seriesId>` when `seriesId` is set; the dashboard shows a "Recurring series" link to `/series` for hosts only.
- [ ] **Step 5: Verify:** `npm run lint`, `npx next typegen && npx tsc --noEmit`, `npm run test:unit`. Do not run the app; the Playwright pass in Task 11 is the runtime check.

---

### Task 10: Export and account-deletion UI

**Files:**
- Modify: `lib/dal/account-export.ts`, `tests/unit/account-export.test.ts`, `components/profile/delete-account-dialog.tsx`, `lib/actions/account.ts` (only if the JB032 path needs different handling), `tests/unit/delete-account-action.test.ts`

**Interfaces:**
- Produces: `AccountExport.series: Record<string, unknown>[]`: rows `{ role, added_at, series: { title, weekday, start_time, end_time, location, price, max_participants, status, first_date, ends_on } }` from `series_hosts` joined to `session_series`, filtered with `.eq("user_id", userId)`.

- [ ] **Step 1: Extend `tests/unit/account-export.test.ts`:** the mocked client has `series_hosts` rows for `ME` and `OTHER`; assert the export `series` contains only `ME`'s rows with the joined fields, that the query used `.eq("user_id", ME)`, and that an admin caller exporting their own account still sees only their own rows. Extend the existing "tables queried" assertion to include `series_hosts`.
- [ ] **Step 2: Extend `tests/unit/delete-account-action.test.ts`:** an RPC error `JB032` returns `{ ok: false, code: "account_owns_series", message }` with the Task 7 message, and is not retried (only JB031 retries).
- [ ] **Step 3: Run both; expect FAIL.**
- [ ] **Step 4: Implement** the export query (added to the `Promise.all`, `must(...)`), the `series` key in the returned object, and the type. In `delete-account-dialog.tsx` show the `account_owns_series` message with a link to `/series` (owners stop or transfer there); same for the admin-deletes-member path if it shares the dialog's error rendering.
- [ ] **Step 5: Run both test files, then `npm run test:unit`; expect PASS.**

---

### Task 11: End-to-end tests and final verification

**Files:**
- Create: `tests/e2e/series.spec.ts`
- Read: `tests/e2e/support/admin.ts`, `fixtures.ts`, `tests/e2e/host-roster.spec.ts` for seeding and cleanup (`sweep.ts` must also delete series rows created by the spec, via the service client, before deleting users)
- Modify: `tests/e2e/support/sweep.ts` and `tests/unit/e2e-sweep.test.ts` if the sweep enumerates tables

The unit and pgTAP tests for each layer already live in Tasks 1–10; this task adds the browser flow and the whole-branch gate.

- [ ] **Step 1: Write `tests/e2e/series.spec.ts`:** a host creates a weekly series with `first_date` tomorrow (Jakarta), sees 8 drafts in the occurrence table, publishes all, and both `/en/sessions` and `/id/sessions` list the published sessions (assert the title appears in each locale); a member visiting `/series` is redirected to `/dashboard`; skip a draft date and see it marked skipped after reload.
- [ ] **Step 2: Update the sweep** so spec-created series are removed (`session_series` delete through the service client; sessions first because of `on delete restrict`).
- [ ] **Step 3: Run `npx playwright test tests/e2e/series.spec.ts` against the local stack the user starts.** If no stack is running, stop here and ask; do not start the app.
- [ ] **Step 4: Whole-branch gate:** `npm run lint`, `npx next typegen && npx tsc --noEmit`, `npm run test:unit`, `rtk proxy npx supabase test db` (all files, expect 0 failures), `bash scripts/test-concurrent-series-generation.sh` and `bash scripts/test-concurrent-registration.sh` (the latter proves no regression), `npm run build` only if the user asks.

---

## Self-review

- **Spec coverage:** goals 1–7 map to Tasks 1–3 (template, generator, host controls), 7–9 (actions/UI), 4/10 (deletion, export). Testing section: idempotency and concurrency (T2 script A/C), window and timezone (070), courts/owner/co-hosts/drilling (070), skip (071), RLS matrix (068, and per-RPC matrices in 070–072), column guard and grant negatives (069, 070), apply template (071), stop/pause/resume/transfer/co-host sync (071–072), `delete_account` (T4). Vitest `seriesSchema` and action mapping (T6, T7). Playwright (T11). Cron (T8). Errors in `lib/errors/rpc.ts` (T7).
- **Order:** the user's order (1)–(11) is kept. Unit tests sit in the task that owns the code (TDD); Task 11 holds the Playwright spec and the final gate.
- **Naming:** RPC names, parameter names and return shapes in Tasks 2–3 match the action calls in Task 7 and the route in Task 8 (`generate_all_series` returns `series, created, failed`).

Plan complete. Waiting for approval before any code.
