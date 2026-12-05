# Recurring sessions (session series)

Full design (project). Status: approved (2026-12-03).

## Why

The community plays weekly with the same venue, time, price, capacity and courts. A host
re-creates each session by hand every week. The pain is host effort; members are not the
problem. A host should define a weekly series once and have its sessions created from it.

This is Core-tier session management. It adds no Future-tier behaviour (no automatic match
generation or rotation).

## Goals

1. A host defines a weekly series once: title, venue, local start and end time, price, capacity,
   waitlist, courts and kind (open play or drilling).
2. Sessions are generated from the series as drafts, ahead of time, without a host clicking
   each week.
3. Generation is idempotent and concurrency-safe: a double click, two hosts clicking together or a
   cron retry never creates a duplicate.
4. A generated session is an ordinary session. A host can edit, publish, cancel or delete it
   with the controls that exist today.
5. Automation can be paused, resumed and stopped, and a single week can be skipped.
6. Co-hosts can run a series day to day. Only the owner (or an admin) changes the template.
7. A series fits account deletion and the personal data export.

## Non-goals

- Biweekly, monthly or any non-weekly pattern.
- "Edit this and following". Template edits do not rewrite existing sessions (see Decisions).
- Automatic publishing. Generated sessions stay drafts until a host publishes them.
- A "new session" email or any member notification when a week is published.
- Overnight sessions (end time on the next day).
- Changing a series' weekday or kind after creation. Create a new series instead.
- Hard-deleting a series from the client. Stop is the end state.
- Anything in the Future tier: automatic match generation, automatic rotation, skill balancing.

## Anti-goals

- A cron retry or double click creates a second session for the same date.
- A template edit changes a published session that members have already registered for.
- A generated session reaches the public pages, the sitemap or members' inboxes without a host
  publishing it.
- A series keeps generating with no owner or no one able to stop it.
- An account deletion silently hands a series to someone, or leaves one running unowned.
- Authorization lives only in the UI. RLS and the RPCs are the enforcement layer.

## Decisions (from the conversation)

| Question | Decision |
|---|---|
| Recurrence | Weekly only. Open-ended, with an optional end date. No occurrence count |
| Generation | A rolling window of future occurrences, filled by one Postgres function. A daily cron and a host "generate now" button both call it |
| Initial state | `status = draft`, `registration_state = closed` (the host chose this over opening registration automatically) |
| Publishing | Per session through the existing edit form, and a bulk "publish drafts in this series" action |
| Template edits | Affect only sessions not yet generated. A separate "apply template to upcoming drafts" button rewrites drafts only |
| Skipping a week | A skip record stops regeneration. A draft for that date is deleted. A published week is cancelled with the existing cancel action |
| Ownership | A series has an owner and co-hosts (`series_hosts`), copied into `session_hosts` on every generated session. Later co-host changes and ownership transfer sync the `session_hosts` rows of the series' draft and scheduled sessions (decided). Live, completed and cancelled sessions keep their rows |
| Account deletion | Blocked while the account owns a non-stopped series (new JB032). The owner stops the series or transfers it to a co-host first |
| Approach | A: typed series tables, a Postgres generator and a Vercel cron |

Calls I made (not discussed in the conversation; check these):

- The window is 8 weeks, a constant in the function, not a column.
- A series is defined by `first_date`. Occurrences fall on `first_date + 7k` days. The weekday is derived from `first_date`, not entered separately.
- No overnight sessions: `end_time > start_time`.
- Deleting a generated session from the client writes a skip record (a delete trigger), so the generator does not recreate it.
- A series has no client delete; the owner stops it. This narrows the earlier "owner can delete" wording.
- Co-hosts must hold the `host` or `admin` role.
- Paused counts as active for JB032, because it can be resumed.
- A separate cron route, `/api/cron/series`, with the same `CRON_SECRET` bearer check as `/api/cron/email`.
- `stop_series` leaves drafts that have participants (added by a host). They are ordinary draft sessions with their own `session_hosts` rows, so JB028 still blocks the owner's account deletion until the owner cancels them. No draft is left without a host.
- A series whose owner no longer holds the `host` or `admin` role, or has no owner row, is auto-paused by the generator and records `last_error` and `last_error_at` on the series. The `/series` pages show the error and the cron response counts failures. An owner or admin fixes it by transfer or role change, then resumes.
- `publish_series_drafts` skips drafts whose `starts_at` is in the past and reports the skipped count. The existing publish path (the edit form) has no other rules, and a draft to scheduled change queues no email, so the bulk RPC needs nothing else.
- `unskip_series_date` removes the record only. The "Unskip" action then calls `generate_series_now`, so the draft returns at once; otherwise the next cron run recreates it.
- No cap on series per host and no maximum `ends_on`. The window already bounds each series to 8 future drafts.
- `sessions.series_id` is `on delete restrict`, not `set null`, so the unique key can never be orphaned. A series is stopped, never deleted, so this only protects against service-role cleanup.

## Approaches

**A. Typed series tables, a Postgres generator and a Vercel cron (chosen).** `session_series`
holds the template as typed columns that repeat the `sessions` CHECKs, so the database rejects
bad data. `sessions` gets `series_id` and `occurrence_date` with a unique key on the pair; the
generator is the only writer of generated sessions. Costs: three tables and about eight RPCs.

**B. The template as a JSON blob on the series (rejected).** Less schema, but the drilling and
price CHECKs would live only in zod. That breaks the rule that the database is the enforcement
layer.

**C. On-demand only, with no cron (rejected).** A host clicks "create next week". It leaves the
weekly manual step that is the problem being solved.

Also considered and dropped: storing an iCal RRULE (built for patterns we ruled out) and
`pg_cron` inside Supabase instead of a Vercel cron (breaks consistency with the existing cron
and complicates the local test stack).

## Design

New migrations are dated after `20261202000004`:

- `20261203000001_session_series_schema.sql`: tables, `sessions` columns, RLS, grants, guards.
- `20261203000002_series_generation.sql`: the generator and the cron entry point.
- `20261203000003_series_host_rpcs.sql`: host-facing RPCs.
- `20261203000004_delete_account_series_blocker.sql`: JB032 in `delete_account`.

After the schema migrations, regenerate `types/supabase.ts`.

### Schema

`session_series`:

| Column | Notes |
|---|---|
| `id uuid pk` | |
| `title, description, location, location_url` | Same types and limits as `sessions` |
| `first_date date not null` | First occurrence, in Asia/Jakarta. Immutable. Must be today or later at creation |
| `weekday smallint` | `generated always as (extract(isodow from first_date)) stored`. For display and filters |
| `start_time time, end_time time` | Local wall-clock time in Asia/Jakarta. `end_time > start_time` |
| `ends_on date null` | Optional last date. `ends_on >= first_date` |
| `price, kind, premium_surcharge_idr, coach_count, seats_per_coach, court_count, max_participants, waitlist_capacity` | Same CHECKs as `sessions`, including `sessions_drilling_shape` and the open-play no-surcharge rule |
| `status series_status` | enum `active`, `paused`, `stopped`; default `active` |
| `created_by uuid null` | `references profiles on delete set null`, like `sessions.created_by` |
| `last_error text null, last_error_at timestamptz null` | Set when the generator auto-pauses the series; cleared on resume |
| `created_at, updated_at, stopped_at` | `set_updated_at` trigger |

`series_hosts (series_id, user_id, role, added_at)`: primary key `(series_id, user_id)`,
`role` reuses `session_host_role`, `user_id references profiles on delete cascade`. A
`series_add_owner` trigger (same shape as `sessions_add_owner`) writes the owner row on insert.
A trigger requires a co-host to hold the `host` or `admin` role.

`series_skips (series_id, occurrence_date, created_by, created_at)`: primary key
`(series_id, occurrence_date)`. Written only by RPCs and a trigger.

`sessions` gains `series_id uuid references session_series on delete restrict`,
`occurrence_date date`, a CHECK that both are null or both set, and
`create unique index sessions_series_occurrence_key on sessions (series_id, occurrence_date) where series_id is not null`.
A `before delete` trigger on `sessions` inserts a skip record for series sessions
(`on conflict do nothing`).

`sessions` grants authenticated table-wide INSERT and UPDATE, so grants alone cannot protect the
two new columns. A `before insert or update` guard trigger raises when `series_id` or
`occurrence_date` is set or changed and `current_user in ('authenticated', 'anon')`. The
generator is `security definer`, runs as the function owner and passes. The builder confirms this
with a pgTAP test.

### RLS and grants

| Table | select | insert | update | delete |
|---|---|---|---|---|
| `session_series` | series host or admin | `host`/`admin` role and `created_by = auth.uid()` | owner or admin, on template columns only | none |
| `series_hosts` | series host or admin | none (`add_series_cohost`) | none (transfer is an RPC) | none (`remove_series_cohost`) |
| `series_skips` | series host or admin | none | none | none |

Update on `session_series` is a column grant limited to: `title, description, start_time,
end_time, location, location_url, price, premium_surcharge_idr, coach_count, seats_per_coach,
court_count, max_participants, waitlist_capacity, ends_on`. `status`, `first_date` and `kind` are
not client-writable. New helpers `is_series_host(id)` and `is_series_owner(id)` mirror
`is_session_host` and `is_session_owner` (both include `is_admin()`).

### Generator

Three functions share one core.

- `series_generate_core(p_series_id uuid) returns int`: no authorization, `revoke` from every role
  except `service_role`-reachable callers. Not callable by clients.
- `generate_series_now(p_series_id uuid) returns int`: `security definer`. Authorizes first
  (`JB004` unauthenticated, `JB008` unknown series, `JB007` not a series host), then calls the core.
- `generate_all_series() returns int`: `service_role` only, for the cron. Loops active series;
  each iteration runs in its own sub-transaction, so one failing series does not stop the rest.

Core algorithm:

1. `select ... from session_series where id = ... for update`. This serializes two concurrent
   calls on the same series. A series that is not `active` returns 0.
2. Find the owner from `series_hosts`. No owner row, or an owner whose profile role is neither `host` nor `admin`: set the series to `paused`, record `last_error`, return 0 (the cron counts it as a failure).
3. Compute occurrence dates `first_date + 7k` with `d >= greatest(first_date, today_jakarta)`,
   `d <= today_jakarta + 56`, `d <= ends_on` when set. Past dates are never generated.
4. Remove dates that have a `series_skips` row.
5. `insert into sessions ... select ... on conflict (series_id, occurrence_date) do nothing
   returning id`. `starts_at = ((d + start_time) at time zone 'Asia/Jakarta')`, same for
   `ends_at`. `created_by` is the owner, status `draft`, `registration_state` `closed`. The
   `sessions_add_owner` trigger writes the owner row.
6. For the new ids only: insert the series' co-hosts into `session_hosts` and insert `court_count`
   courts (`court_number` 1..n).

The unique key is the idempotency guarantee. The row lock only makes concurrent calls queue instead
of racing. No registration data is touched, so no session advisory lock is needed.

### Host RPCs

All are `security definer`, authorize before any lock, and run inside one transaction.

| RPC | Who | Behaviour |
|---|---|---|
| `generate_series_now` | any series host | Calls the core. Raises if the series is not active |
| `publish_series_drafts(p_series_id, p_through date default null)` | any series host | Sets `status = scheduled` and `registration_state = open` on draft series sessions that start in the future, optionally up to a date. Returns published and skipped counts |
| `skip_series_date` / `unskip_series_date` | any series host | Skip: deletes the draft for that date if one exists, inserts a skip record. A date that has a non-draft session raises (use cancel). Unskip removes the record |
| `apply_series_template` | any series host | Rewrites template columns, `starts_at`, `ends_at` and the courts of draft series sessions that have no participant rows. Returns updated and skipped counts. Never touches non-draft sessions |
| `set_series_status` | owner or admin | `active` to `paused` and back. Raises on a stopped series |
| `stop_series` | owner or admin | Sets `stopped`, deletes draft series sessions that have no participants. Drafts with participants stay and are reported |
| `add_series_cohost(p_series_id, p_user_id)` / `remove_series_cohost(p_series_id, p_user_id)` | owner or admin | Change `series_hosts` and the same user's `session_hosts` rows on the series' draft and scheduled sessions, in one transaction. The user must hold the `host` or `admin` role. The owner cannot be removed |
| `transfer_series_ownership(p_series_id, p_new_owner)` | owner or admin | The new owner must be a co-host. Swaps the two roles in `series_hosts` and in `session_hosts` on the series' draft and scheduled sessions. Live, completed and cancelled sessions keep their rows |

New error codes (JB032 onward; the builder fixes the numbers and adds them to `lib/errors/rpc.ts`):
`JB032` account owns an active series (`delete_account`), series is stopped or paused for the
requested action, a published week cannot be skipped (use cancel), new owner is not a co-host.

### Server Actions and validation

`lib/actions/series.ts`: `createSeries` (inserts the series, then calls `generate_series_now` so
the host sees drafts at once), `updateSeries`, `setSeriesStatus`, `stopSeries`,
`generateSeriesNow`, `publishSeriesDrafts`, `skipSeriesDate`, `unskipSeriesDate`,
`applySeriesTemplate`, `addSeriesCohost`, `removeSeriesCohost` (both call the RPCs above), `transferSeriesOwnership`. Each
mirrors `lib/actions/sessions.ts`: zod parse, `getCurrentUser`, RPC or insert through the
user-scoped client, `failFromRpc`, then revalidation.

`lib/validation/series.ts` builds its fields from the same validators as `sessionSchema` (title,
description, URL, price, kind, coach fields, capacity, waitlist) so there is one definition per
field. The builder extracts the shared validators from `lib/validation/session.ts` without
changing `sessionSchema`'s behaviour. The series times are wall-clock strings (`HH:mm`) and
`firstDate`/`endsOn` are plain dates. They are interpreted as Asia/Jakarta only in SQL, so the
`isZonedInstant` check does not apply to them.

Revalidation: publishing (single or bulk) calls `publicSessionRevalidationPaths()` and
`/dashboard`, the same as `updateSession`. Generation, skip, apply, pause, stop and transfer touch
only drafts or series pages and revalidate `/series` paths. They need no public revalidation.

### Cron

`app/api/cron/series/route.ts` copies the auth of `app/api/cron/email/route.ts` (`CRON_SECRET`
bearer, `timingSafeEqual`), calls `generate_all_series` with the service client and returns
`{ series, created }`. `vercel.json` gains `{ "path": "/api/cron/series", "schedule": "30 11 * * *" }`.
The daily run is the catch-up: a missed or retried run produces the same result.

### UI

- `/series`: the host's series list (status, weekday, time, next draft).
- `/series/new`: create form.
- `/series/[id]`: template form (owner/admin), an occurrence table for the window (date, status,
  skip/unskip, link to the session), "Generate now", "Publish drafts", "Apply template to
  drafts" (confirm; it overwrites hand edits on drafts), pause/resume, stop, co-host list and
  ownership transfer.
- The session manage page shows a badge linking to its series. The dashboard links to `/series`.
- Gating uses `requireHost` as a convenience only, like `app/(app)/sessions/new/page.tsx`.

### Interaction with existing features

- **Drilling:** the template carries `kind`, coach fields and the surcharge. The generator
  satisfies `sessions_drilling_shape` (capacity and courts derive from coaches). Later capacity
  changes per week use `adjust_session_capacity`.
- **Premium and price:** copied from the template. Registration reads the session row.
- **Email:** drafts and publishing send nothing. `queue_session_email` fires only on cancel and
  edits to scheduled sessions, and no "new session" email type exists. Cancelling a published
  week uses the existing path and emails its registrants.
- **Auto album:** unchanged; it triggers on `live`.
- **Public pages and sitemap:** unchanged for drafts; they appear once published.
- **Account deletion:** `delete_account` gets a check after JB028: raise JB032 when the user owns
  a series with `status <> 'stopped'`. The error message and the account-deletion UI tell the
  owner to stop the series or transfer it. A stopped series keeps its history; the owner's
  `series_hosts` row is removed by the existing profile cascade and `created_by` becomes null.
  Admin deletion hits the same blocker; an admin can stop or transfer first. The builder copies
  the latest `delete_account` definition whole and adds only the new check, then extends the
  account-deletion tests.
- **Personal data export:** `lib/dal/account-export.ts` gains `series`: the user's rows from
  `series_hosts` joined with title, weekday, times, location, price, capacity, status, dates and
  role. The query filters on the caller explicitly, because RLS lets admins read other people's
  rows.

## Testing

pgTAP, following the numbering in `supabase/tests/`:

- Idempotency: generate twice, same rows. Two concurrent connections on the same series, using the
  barrier pattern of `scripts/test-concurrent-registration.sh`.
- Window and timezone: dates, 08:00 Jakarta stored as 01:00 UTC, no past dates, `ends_on`.
- Courts, owner row and co-host rows on every generated session. Drilling shape.
- Skip: draft deleted, record blocks regeneration, delete trigger tombstone, published week refused.
- RLS matrix: visitor, member, co-host, owner, outsider host, admin, for every table and RPC.
- Column guard: a client cannot set `series_id` or `occurrence_date`; grant surface negatives like
  `022_grant_surface_negatives`.
- Apply template: drafts with participants skipped, non-drafts untouched, courts reconciled.
- Stop, pause, resume, transfer. Co-host add, remove and transfer sync draft and scheduled sessions and leave live and finished ones alone.
- `delete_account`: JB032 for active and paused owners, allowed after stop, allowed for a co-host.

Vitest: `seriesSchema` and the shared validators, action result mapping. Playwright: create a
series, see drafts, publish all, see the sessions on the public list in both locales.

## Future cost

- Auto-publish (not asked for): additive. A `registration_opens_days_before` column and a cron
  step; draft-by-default keeps it safe to add.
- Biweekly: one `interval_weeks` column and a modulo on the date series. Monthly needs a different
  date model, so it is a redesign.
- "Edit this and following": needs per-field override tracking on `sessions`; the current design
  has none.
- New-week email: a new `email_type` and an insert on publish.

## Left to the builder

- Final error code numbers and their names in `lib/errors/rpc.ts`.
- Exact `apply_series_template` column list, as long as non-draft sessions are never touched.
- Index choices and the exact naming of helpers and policies, following `20260911000007_rls_helpers.sql`.
- Whether the occurrence table reads the window with one query or one per week.
- The visual design of the `/series` pages, following `.agents`-style reference screens already in `app/(app)/sessions/`.
