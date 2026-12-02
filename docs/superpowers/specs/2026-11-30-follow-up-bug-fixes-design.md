# Follow-up bug fixes: public session cache, pre-lock auth, transfer in a match

Short design (small change). Source: "Fine to leave" items in
`docs/superpowers/core-schema-follow-ups.md`, From the premium membership work.

## Why

Three small, real bugs from that list:

1. Visitors see stale session details after a host edits a session.
2. Any signed-in user can queue on a session's advisory lock.
3. A transfer can leave a cancelled player in a live match.

## Goals

- **Bug 1.** After a host edits, resizes, cancels, closes or starts a session, the public list
  and detail pages refresh in every locale.
- **Bug 2.** `transfer_participation` and `adjust_session_capacity` refuse unauthorized callers
  before they take the session advisory lock.
- **Bug 3.** A seat whose holder is in a `scheduled` or `in_progress` match cannot be
  transferred, by a host or a member. The error is new code `JB027`.

## Non-goals

- `cancel_session` / `close_session` RPCs. The row-then-advisory deadlock edge stays an accepted
  risk, tracked separately.
- The same in-match gap on a host cancel through `host_set_participant_status`. Log it as a new
  follow-up instead.
- Moving a match slot to the replacement player.

## Findings that shaped the design

- `adjust_session_capacity` already takes the advisory lock before `select ... for update` on
  the sessions row. That is the same order as `start_session`, so lock order is not changed. The
  follow-ups entry that says otherwise is wrong, and the doc update says so.
- Only `startSession` revalidates the public pages correctly, with the `[locale]` pattern forms.
  `updateSession`, `cancelSession` and `closeSession` use a literal `"/sessions"`. That literal
  reaches only the default-locale list and never the detail page. `adjustCoachCount` touches
  neither page.

## Approaches

**Bug 1.**
- Picked: route path patterns, through a shared helper. This is the existing pattern
  (`lib/gallery/revalidate.ts`, `lib/socials/revalidate.ts`), and the bundled Next docs cover
  the route-group form.
- Rejected: `revalidateTag`. The public pages read through the Supabase client, not `fetch`,
  so this needs new cache-tag wrapping in the DAL: more change and a second pattern.

**Bug 2.**
- Picked: move the authorization check before the lock and remove the copy after it. This
  matches `host_add_participant`.
- Rejected: check both before and after the lock. That only guards against host status being
  revoked mid-call, and `host_add_participant` doesn't do it either.

**Bug 3.**
- Picked (owner choice, 2026-11-30): block the transfer with `JB027`. Hosts keep their override
  (rule 3): they cancel or complete the match with the existing controls, then transfer.
- Rejected: leave it as a host override, or move the match slot to the replacement. The
  replacement isn't checked in, so moving the slot would mean changing `guard_match_player`.

## Design

### Bug 1: app code

- Add `lib/sessions/revalidate.ts` with `publicSessionRevalidationPaths(): RevalidationPath[]`.
  It returns:
  - `{ path: "/[locale]/(marketing)/sessions", type: "page" }`
  - `{ path: "/[locale]/(marketing)/sessions/[id]", type: "page" }`
- Call the helper from `updateSession`, `cancelSession`, `closeSession`, `startSession` (this
  replaces its inline pair) and `adjustCoachCount`. In the first three it replaces the literal
  `revalidatePath("/sessions")`. Keep the existing `/manage` and `/dashboard` calls.
- `createSession` keeps its literal `"/sessions"` call but should use the helper too. A new
  session is not on any detail page, but the list goes stale the same way.
- Add a unit test for the helper's return value, like any existing gallery or socials helper
  test.

### Bug 2: new migration

`20261130000001_pre_lock_authorization.sql` redefines both functions with no signature change.

- **`transfer_participation`.** Read `session_id, user_id` of the seat without a lock. If the
  seat is missing, raise `JB008` as now. Then check `is_session_host(session)` or
  `coalesce(seat.user_id = auth.uid(), false)`, and raise `JB007` before
  `pg_advisory_xact_lock`. This is safe because a row's `user_id` never changes; a transfer
  creates or revives the target's own row. After the lock, the function still reads the seat
  `for update` for the status checks, and keeps `v_is_host` for the `starts_at` rule.
- **`adjust_session_capacity`.** Raise `JB007` if not `is_session_host(p_session_id)`, before
  the lock. For a missing session, a non-admin now gets `JB007` instead of `JB008`, which is
  also no longer a session-existence oracle. An admin still gets `JB008` after the lock.
- Update the header comments for the new order. Use the same grants and revokes as the
  originals.

### Bug 3: new migration

`20261130000002_transfer_active_match_guard.sql` redefines `transfer_participation`. It builds
on the Bug 2 body; one migration for both is also fine, as the builder's call.

- After `select ... for update` on the seat, and before any write, raise `JB027` if a
  `match_players` row for `v_old.id` joins a match with status in
  `('scheduled', 'in_progress')`.
- This is race-free: `guard_match_player` locks the participant row `for update` before it
  inserts. So a concurrent `create_match` either commits first and is seen here, or waits for
  this transaction, sees the row cancelled, and fails its checked-in / session checks. The
  cancelled row keeps `checked_in_at`, so verify what `guard_match_player` does with a cancelled
  but checked-in row. If it accepts it, that is a pre-existing gap: log it, don't widen scope.
- Map `JB027` in `lib/errors/rpc.ts`, to `player_busy` like `JB017` or to its own message,
  whichever the existing map's style supports. Add it to the header comment list. Add or extend
  a unit test for the mapping.
- Give the transfer UI the message for this code, following `ux-writing` and the existing
  error-copy pattern. Something like "This player is in an active match. Finish or cancel the
  match first."

### Tests

- **pgTAP `061_pre_lock_authorization.test.sql`.** Use its own fixture UUID prefix and no seed
  rows.
  - A non-host calls `adjust_session_capacity` on a missing session and gets `JB007`; the old
    code gives `JB008`.
  - Regression checks for the existing `JB007` and `JB008` paths of both functions, including
    the guest seat (`user_id` null) and a non-owner member.
- **pgTAP `062_transfer_active_match_guard.test.sql`.**
  - A host transfers a checked-in player in a `scheduled` match: `JB027`.
  - Same for an `in_progress` match: `JB027`.
  - The match is `completed` or `cancelled`: the transfer succeeds.
  - A different player in the match doesn't block the transfer.
  - The old code passes all of these through, so the `JB027` cases fail on it.
- **Concurrency: new scenario D in `scripts/test-concurrent-drilling.sh`.** One connection holds
  `pg_advisory_xact_lock(session_lock_key(s))`. A non-host calls each RPC with
  `set lock_timeout = '200ms'`. The new code must return `JB007`; the old code returns `55P03`.
  Run it against the old code first to prove the scenario goes red.
- **Run:**
  - `ONLY='transfer|capacity' ./scripts/test-mutation-guards.sh`. Add mutations for the
    pre-lock checks and the `JB027` guard if the script's list is manual.
  - `npx supabase test db`
  - `npm run test:unit`
  - typecheck and lint
  - all `scripts/test-concurrent-*.sh`
- Regenerate `types/supabase.ts`. Signatures don't change, so a no-op diff is expected.

### Docs

In `core-schema-follow-ups.md`:

- Mark the three items resolved, each with its migration and test.
- Correct the lock-order claim.
- Add a new item: a host cancel of an in-match player has no guard.

## Left to the builder

- Fixture UUID prefixes and exact test numbering.
- The exact `JB027` mapping key, and the UI copy.
- Whether Bug 2 and Bug 3 share one migration.
