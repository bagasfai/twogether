# Follow-up Bug Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix three bugs in Jakbar Twogether:
- public session pages go stale after host edits
- authorization runs after the advisory lock in `transfer_participation` / `adjust_session_capacity`
- a seat can be transferred while its holder is in an active match

**Architecture:** One shared revalidation helper for the public session pages. Two new
migrations: one moves the authorization check before `pg_advisory_xact_lock`, the other adds a
`JB027` guard inside `transfer_participation` under the participant row lock. pgTAP covers the
observable behaviour. A new scenario in `scripts/test-concurrent-drilling.sh` proves that the
check now runs before the lock.

**Tech Stack:** Next.js App Router (`revalidatePath`), Supabase Postgres (plpgsql, pgTAP),
vitest, bash + psql.

**Spec:** `docs/superpowers/specs/2026-11-30-follow-up-bug-fixes-design.md`

## Global Constraints

- **Migrations.** Never edit an applied migration; every file in `supabase/migrations/` counts
  as applied. New files are `20261130000001_pre_lock_authorization.sql` and
  `20261130000002_transfer_active_match_guard.sql`.
- **Function signatures.** Keep them unchanged, with the same `security definer`,
  `search_path`, isolation check and the grant / revoke block as the originals.
- **pgTAP tests.**
  - Files: `supabase/tests/061_pre_lock_authorization.test.sql` and
    `supabase/tests/062_transfer_active_match_guard.test.sql`.
  - Fixture UUID shapes: `0000NNNN-0061-0061-0061-000000000000` and `...-0062-...`, the same
    style as 043.
  - No seed rows.
  - Run in a `begin; ... rollback;` wrapper.
- **Proof.** Each new test must be shown red against the old code before the fix goes in.
- **Comments.** No explanatory comments in code beyond the migration header and the existing
  style of comment blocks.
- **Commits.** Do not commit; the owner says when. The "Commit" steps below become "stage
  nothing, move on".
- **Next.js.** Before touching `revalidatePath`, read
  `node_modules/next/dist/docs/01-app/03-api-reference/04-functions/revalidatePath.md`.
- **Types.** Regenerate `types/supabase.ts` after the migrations. Signatures don't change, so
  the diff should be empty.

## Review Focus

1. **A guest seat (`user_id` null) with a non-host caller.** The pre-lock check must still raise
   `JB007`; a NULL comparison must never let the caller through. Test: 061.
2. **A seat whose old match is `completed` or `cancelled`.** It must still transfer; only
   `scheduled` / `in_progress` block. Test: 062.
3. **A non-host on a missing session.** `adjust_session_capacity` must return `JB007` (was
   `JB008`). An admin on a missing session still gets `JB008`. Test: 061.
4. **The seat holder handing over their own seat while in a match.** The guard must block the
   member path too, not only hosts. Test: 062. A member can only hit this before `starts_at`
   on a live session, so the fixture uses a live session starting in the future.
5. **`JB027` in the replace-seat dialog.** It must show its own text, not the `player_busy` copy
   ("A player in this match is already in another active match."), which is wrong here. Test:
   the `rpc-errors` unit test.

---

### Task 1: Public session revalidation helper

**Files:**
- Create: `lib/sessions/revalidate.ts`
- Create: `tests/unit/session-revalidate.test.ts`
- Modify: `lib/actions/sessions.ts`
  - `createSession` ~94-95
  - `updateSession` ~157-159
  - `cancelSession` ~189-191
  - `closeSession` ~219-221
  - `startSession` ~242-246
- Modify: `lib/actions/capacity.ts:31-33`

**Interfaces:**
- Consumes: `RevalidationPath` from `@/lib/gallery/revalidate`.
- Produces: `publicSessionRevalidationPaths(): RevalidationPath[]`.

- [ ] **Step 1: Write the failing test** in `tests/unit/session-revalidate.test.ts`. Model it
  on `tests/unit/socials-revalidate.test.ts`:

```ts
expect(publicSessionRevalidationPaths()).toEqual([
  { path: "/[locale]/(marketing)/sessions", type: "page" },
  { path: "/[locale]/(marketing)/sessions/[id]", type: "page" },
]);
```

- [ ] **Step 2: Run the test.** Run `npx vitest run tests/unit/session-revalidate.test.ts`.
  Expect a FAIL: the module is not found.
- [ ] **Step 3: Implement the helper** in `lib/sessions/revalidate.ts`. Add one short comment
  in the style of `lib/socials/revalidate.ts`: the pattern form covers every locale, and the
  `[id]` page needs `type: "page"`.
- [ ] **Step 4: Wire the five session actions.** In each of `createSession`, `updateSession`,
  `cancelSession`, `closeSession` and `startSession`:
  - Replace `revalidatePath("/sessions")`, or `startSession`'s two inline pattern calls and the
    comment above them, with `for (const { path, type } of publicSessionRevalidationPaths()) revalidatePath(path, type);`.
  - Keep the `/manage` and `/dashboard` calls.
- [ ] **Step 5: Wire `adjustCoachCount`.** Add the same loop after its existing calls in
  `capacity.ts`.
- [ ] **Step 6: Check the result.** Run `npx vitest run tests/unit/session-revalidate.test.ts`.
  Expect a PASS. Then run `grep -n 'revalidatePath("/sessions")' lib/actions`. Expect no
  matches.

---

### Task 2: Authorization before the advisory lock

**Files:**
- Create: `supabase/migrations/20261130000001_pre_lock_authorization.sql`
- Create: `supabase/tests/061_pre_lock_authorization.test.sql`

**Interfaces:**
- Consumes: the current bodies of `transfer_participation` (`20261028000004`) and
  `adjust_session_capacity` (`20261028000005`). These are the latest definitions; confirm with
  `grep -l "function public.transfer_participation" supabase/migrations`.
- Produces: the redefined `transfer_participation(uuid, uuid)`, which Task 3 builds on.

- [ ] **Step 1: Write the failing pgTAP test** `061_pre_lock_authorization.test.sql`.
  - **Fixtures:**
    - users: 01 host (`role = 'host'`), 02 admin (`role = 'admin'`), 03 seat owner,
      04 outsider, 05 target
    - one scheduled drilling session, 3 days out, hosted by 01
    - a confirmed member seat for 03
    - a confirmed guest seat (`user_id` null): copy the guest insert shape from
      `043_transfer_participation.test.sql`
  - **Assertions:** run each one as `authenticated` with `request.jwt.claims` set to the
    caller.
    - `throws_ok` adjust_session_capacity(`gen_random_uuid()`, 2) as 04 → `JB007`. This fails
      on the old code, which returns `JB008`.
    - `throws_ok` adjust_session_capacity(`gen_random_uuid()`, 2) as 02 → `JB008`.
    - `throws_ok` adjust_session_capacity(session, 2) as 04 → `JB007`.
    - `throws_ok` transfer_participation(`gen_random_uuid()`, 05) as 04 → `JB008`.
    - `throws_ok` transfer_participation(member seat, 05) as 04 → `JB007`.
    - `throws_ok` transfer_participation(guest seat, 05) as 04 → `JB007`.
    - `lives_ok` transfer_participation(member seat, 05) as 03.
- [ ] **Step 2: Run the test.** Run `npx supabase test db`. Expect 061 to fail on the first
  assertion: got `JB008`, wanted `JB007`. Everything else passes.
- [ ] **Step 3: Write the migration** `20261130000001_pre_lock_authorization.sql`. Copy both
  function bodies verbatim, then:
  - **In `transfer_participation`:**
    - Change the unlocked lookup to `select session_id, user_id into v_session_id, v_owner`.
    - Right after the `JB008` check, set `v_is_host := public.is_session_host(v_session_id)`.
    - Raise `JB007` unless `v_is_host or coalesce(v_owner = v_user, false)`.
    - Then take the advisory lock.
    - Delete the post-lock auth block, and keep the guest-seat comment by the new check.
  - **In `adjust_session_capacity`:** move the `is_session_host` / `JB007` block to just after
    the `JB004` check, before `pg_advisory_xact_lock`.
  - **Header comment:**
    - Say the check runs before the lock so that unauthorized callers never queue on it.
    - Say `user_id` on a participant row never changes, which is why the unlocked read is
      enough.
    - Say `adjust_session_capacity` was already advisory-then-row, so lock order is unchanged.
- [ ] **Step 4: Apply and run.** Run `npx supabase migration up`, then `npx supabase test db`.
  Expect 061 to PASS, and 043, 043a, 044, 044a, 045 and 055 to stay green.

---

### Task 3: `JB027` guard on transfer during an active match

**Files:**
- Create: `supabase/migrations/20261130000002_transfer_active_match_guard.sql`
- Create: `supabase/tests/062_transfer_active_match_guard.test.sql`
- Modify: `lib/errors/rpc.ts`
  - the header list ~34
  - `RPC_CODE_MAP` ~62
  - `MESSAGES` ~91
- Modify: `tests/unit/rpc-errors.test.ts:32`

**Interfaces:**
- Consumes: the `transfer_participation` body from Task 2.
- Produces:
  - the SQLSTATE `JB027`
  - the app code `"player_in_match"`, with the message
    `"This player is in an active match. Finish or cancel the match first."`
  - `components/sessions/replace-seat-dialog.tsx` already toasts `result.message` for codes
    other than `invalid_state`, so the dialog needs no change.

- [ ] **Step 1: Write the failing pgTAP test** `062_transfer_active_match_guard.test.sql`.
  - **Fixtures:** insert as postgres before switching role.
    - users: 01 host, 02 member A (holder), 03 member B, 04 target, 05 member C
    - one `live` drilling session hosted by 01 with `starts_at = now() + interval '1 day'`, so
      the member path is open
    - one court
    - confirmed and checked-in (`checked_in_at = now()`) participants for A, B and C
    - matches inserted directly: M1 `scheduled` with A and B; M2 `in_progress` on a second
      session copy; M3 `completed` with C
    - Inserting `match_players` fires `guard_match_player`, so the players must be checked in
      and in the same session. Use fresh sessions per case where one player is needed in two
      matches.
  - **Assertions:**
    - host transfers A's seat (`scheduled` match) → `throws_ok ... 'JB027'`
    - member A transfers own seat → `JB027`
    - host transfers a holder in an `in_progress` match → `JB027`
    - host transfers C (only a `completed` match) → `lives_ok`
    - set M1 to `cancelled`, then the host transfers A → `lives_ok`
    - after the blocked attempts, A's row is still `confirmed` with `replaced_by` null:
      `results_eq`
- [ ] **Step 2: Run the test.** Run `npx supabase test db`. Expect 062 to fail: the `JB027`
  cases succeed on the current code.
- [ ] **Step 3: Write the migration.** Redefine `transfer_participation` from Task 2's body.
  Right after the `JB022` status check, add:

```sql
if exists (
  select 1 from public.match_players mp
    join public.matches m on m.id = mp.match_id
   where mp.participant_id = v_old.id
     and m.status in ('scheduled', 'in_progress')
) then
  raise exception 'seat holder is in an active match' using errcode = 'JB027';
end if;
```

  In the header, explain why this is race-free:
  - `guard_match_player` locks the participant row `for update` before its insert, so it
    serialises with this function's `for update` on `v_old`.
  - Add `JB027` to the Errors list.
- [ ] **Step 4: Apply and run.** Run `npx supabase migration up`, then `npx supabase test db`.
  Expect 061 and 062 to PASS and the whole suite to stay green.
- [ ] **Step 5: Write the failing unit test.** Add `["JB027", "player_in_match"]` to `cases`
  in `tests/unit/rpc-errors.test.ts`, plus one assertion that
  `mapRpcError({ code: "JB027" }).message` equals the Produces message. Run
  `npx vitest run tests/unit/rpc-errors.test.ts`. Expect a FAIL.
- [ ] **Step 6: Map the code.** In `lib/errors/rpc.ts`:
  - add the header line
    `JB027 seat holder is in a scheduled or in-progress match (transfer_participation)`
  - add `JB027: "player_in_match"`
  - add the `MESSAGES` entry
- [ ] **Step 7: Check the result.** Re-run the unit test and expect a PASS. Then run
  `npx tsc --noEmit` and expect a clean result: the `MESSAGES` `Record` forces the new key.

---

### Task 4: Concurrency proof for pre-lock authorization

**Files:**
- Modify: `scripts/test-concurrent-drilling.sh`
  - the header ~10
  - a new block after the round loop, ~236
  - the PASS line

**Interfaces:**
- Consumes: the existing `HOST_ID`, `uid`, `sid`, `setup_round`, `drop_round`, `TMPDIR` and
  `DB_URL`. It runs once, not per round.

- [ ] **Step 1: Add scenario D.** Add it to the header as: `D  a non-host calling transfer /
  capacity while the session lock is held fails fast with JB007, never queues`. The block does
  the following:
  1. After the round loop, run `setup_round 1` again for fixtures, using session `$(sid 1 A)`
     and owner `$(uid 1 1)`. The auth users exist only for rounds 1..ROUNDS, so don't use
     round 0. Use round 1 ids throughout the steps below.
  2. Start a background holder:
     `psql ... -c "begin; select pg_advisory_xact_lock(public.session_lock_key('<sid>')); select pg_sleep(3); commit;"`
  3. Sleep 0.5s.
  4. For each of `transfer_participation('<A1 seat>', '<uid 1 2>')` and
     `adjust_session_capacity('<sid>', 2)`, run as outsider `$(uid 1 9)` inside
     `begin; set local role authenticated; set local request.jwt.claims=...; set local lock_timeout = '200ms'; <stmt>; commit;`.
     Write each run to its own `.out` file.
  5. Assert that each output contains `JB007` and does not contain `55P03` or
     `lock timeout`. If not, print the output and set `fail=1`.
  6. `wait` for the holder, then `drop_round`.
- [ ] **Step 2: Prove scenario D goes red on the old code.**
  1. Stash the migration: `mv` both `20261130*.sql` files into the scratchpad.
  2. Run `npx supabase db reset`.
  3. Run `ROUNDS=1 ./scripts/test-concurrent-drilling.sh`.
  4. Expect scenario D to FAIL with `55P03` / lock timeout. Record the output.
  5. Restore both files and run `npx supabase db reset`.
- [ ] **Step 3: Run it against the new code.** Run `./scripts/test-concurrent-drilling.sh`.
  Expect a PASS line that names 4 scenarios and no deadlock.

---

### Task 5: Full verification, types, follow-ups doc

**Files:**
- Modify: `types/supabase.ts` (regenerated)
- Modify: `docs/superpowers/core-schema-follow-ups.md`, ~300-311 and the drilling section

- [ ] **Step 1: Regenerate the types.** Run
  `npx supabase gen types typescript --local > types/supabase.ts`, then
  `git diff --stat types/supabase.ts`. Expect no diff.
- [ ] **Step 2: Run the mutation pass.** Run
  `ONLY='transfer|capacity' ./scripts/test-mutation-guards.sh`. Expect no SURVIVED lines. The
  script mutates policies and triggers only; if no mutation id matches, record "0 mutations
  matched".
- [ ] **Step 3: Run the full suites.** Run each of the following, and expect every one to
  pass:
  - `npx supabase test db`
  - `npm run test:unit`
  - `npx tsc --noEmit`
  - `npm run lint`
  - every `scripts/test-concurrent-*.sh`

  If anything goes red, stop and report the output.
- [ ] **Step 4: Update the follow-ups doc.**
  - Rewrite each of the three items as **Resolved (`<migration>`, test `<file>`)**, followed by
    a one-line "Was:" in the style of the resolved items above them:
    - Bug 1 → `lib/sessions/revalidate.ts` plus `tests/unit/session-revalidate.test.ts`
    - Bug 2 → `20261130000001` plus `061` plus scenario D
    - Bug 3 → `20261130000002` plus `062`
  - In the Bug 2 entry, note that `adjust_session_capacity` was already advisory-then-row, so
    the lock-order clause was wrong.
  - Add a new item: `host_set_participant_status` can cancel a player in an active match, and
    there is no guard (same class as `JB027`).
  - Add a new item, but only if you confirm it: `guard_match_player` does not check
    `participants.status`, so a cancelled row with `checked_in_at` set can be added to a match.
    To check, insert `match_players` for a cancelled, checked-in row in a scratch transaction
    and roll back.
- [ ] **Step 5: Report.** Report each command's result, the old-code red evidence from Task 2
  Step 2, Task 3 Step 2 and Task 4 Step 2, and the files changed. Do not commit.
