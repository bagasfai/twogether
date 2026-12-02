# Account Deletion and Data Export Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Members can download everything stored about them as JSON and delete their own account immediately; admins can delete a member; history and report totals stay correct through anonymization.

**Architecture:** One migration reshapes FKs and adds `anonymized_at` so history rows can outlive the person. A `security definer` RPC `delete_account(p_user_id)` checks blockers, cancels upcoming registrations through the normal status path (so promotion and refund triggers run), forfeits memberships, detaches history, clears Storage ownership and returns the avatar paths. A server action then deletes those objects and the auth user with the service client. Reports gain one aggregate "Former members"/"Former hosts" row. Export is a route handler reading with the user's own client plus explicit `user_id` filters.

**Tech Stack:** Next.js App Router (read `node_modules/next/dist/docs/` before writing route handlers or server actions), Supabase Postgres + pgTAP, supabase-js, zod, react-hook-form, shadcn/ui, Vitest, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-02-account-deletion-data-export-design.md`

## Global Constraints

- Every new RPC: `security definer`, `set search_path = public, pg_temp`, read-committed guard raising `JB006`, authorization checked **before** any advisory lock, `revoke execute ... from public, anon`, `grant execute ... to authenticated`.
- New error codes: `JB028` owns a `draft`/`scheduled`/`live` session, `JB029` last admin, `JB030` active registration in a `live` session. Map through `lib/errors/rpc.ts` only by code, never by message.
- Lock order inside `delete_account`: all session advisory locks first, in ascending session id order, then membership rows. Same order as `register_for_session` (advisory lock, then membership).
- Clients get no UPDATE grant on any `anonymized_at` column.
- Service client (`lib/supabase/service.ts`) only for: Storage object deletion, `auth.admin.deleteUser`, and the export's `member_levels` read. Nothing else.
- Copy in `(app)` is hardcoded English like the rest of `(app)` (the spec says "i18n'd through `messages/`", but `messages/` only covers marketing pages; follow the code). Labels: `"Former member"`, `"Former members"`, `"Former host"`, `"Former hosts"`.
- Export filename: `twogether-export-YYYY-MM-DD.json`; headers `Content-Disposition: attachment; filename="..."`, `Cache-Control: private, no-store`.
- Regenerate types after every migration: `npx supabase gen types typescript --local > types/supabase.ts`.
- No new dependencies.

## Review Focus

1. **A host or admin exports their data** → only their own rows, never other members' participations or memberships (RLS returns them all). Pinned in Task 6.
2. **Deletion retried after the auth delete failed** (RPC committed, `deleteUser` threw) → second call succeeds and finishes the delete, no error from "nothing to cancel". Pinned in Task 3 (RPC idempotency) and Task 7 (action retry).
3. **Member deletes while waitlisted in the same session another member is confirmed in, and a third is waitlisted** → the waitlisted order stays intact and only a freed confirmed seat promotes. Pinned in Task 3.
4. **Confirmation email typed with different case or surrounding spaces** → accepted; a different email → rejected without calling the RPC. Pinned in Task 7.
5. **Admin deletes their own account through the admin table** → refused in UI (no delete button on own row); self-delete goes through the profile page. Pinned in Task 9.

---

### Task 1: Schema for anonymizable history

**Files:**
- Create: `supabase/migrations/20261202000001_account_deletion_schema.sql`
- Create: `supabase/tests/063_account_deletion_schema.test.sql`
- Modify: `types/supabase.ts` (regenerated)

**Interfaces:**
- Produces: `participants.anonymized_at timestamptz`, `memberships.anonymized_at timestamptz`, `memberships.user_id` nullable, `session_hosts.id uuid` PK, `session_hosts.user_id` nullable, `session_hosts.anonymized_at timestamptz`. Constraint name `participants_member_guest_or_former` replaces `participants_member_xor_guest`.

- [ ] **Step 1: Write the failing pgTAP test** `063_account_deletion_schema.test.sql` (follow the fixture style of `061_pre_lock_authorization.test.sql`, ids with `-0063-`). Assertions:
  - `has_column` for the three `anonymized_at` columns and `session_hosts.id`.
  - `col_is_null('public','memberships','user_id')`, `col_is_null('public','session_hosts','user_id')`, `col_is_null('public','announcements','created_by')`.
  - `col_is_pk('public','session_hosts','id')`; a duplicate `(session_id, user_id)` insert `throws_ok` with `23505`.
  - participants check: insert `(user_id null, guest_name null, anonymized_at now())` lives; `(user_id set, anonymized_at set)` and `(user_id null, guest_name null, anonymized_at null)` both `throws_ok` `23514`.
  - FK delete rules: deleting a profile that authored an announcement, uploaded a gallery photo, registered a guest and set a member level succeeds, and each referencing column is null afterwards.
  - grants: `has_column_privilege('authenticated', 'public.participants', 'anonymized_at', 'UPDATE')` is false; same for `memberships` and `session_hosts`.
- [ ] **Step 2: Run** `npx supabase test db` — Expected: FAIL on `063` (missing columns).
- [ ] **Step 3: Write the migration.** For each FK, `drop constraint <name>, add constraint <name> foreign key (...) references public.profiles (id) on delete set null` (pattern of `20260924000002_session_created_by_set_null.sql`). For `session_hosts`: add `id uuid not null default gen_random_uuid()`, drop the PK, add `primary key (id)`, add `unique (session_id, user_id)`, then drop not null on `user_id`. Grep migrations for `on conflict (session_id, user_id)` on `session_hosts` to confirm the unique constraint still serves them.
- [ ] **Step 4: Run** `npx supabase db reset && npx supabase test db` — Expected: all PASS, including every earlier test file.
- [ ] **Step 5: Regenerate types** and run `npx tsc --noEmit` — Expected: no errors (nullable `user_id` on memberships/session_hosts may surface type errors in `lib/dal`; fix with a null guard, not a cast).
- [ ] **Step 6: Commit** `feat(db): make history rows anonymizable`.

### Task 2: Error codes

**Files:**
- Modify: `lib/errors/rpc.ts`
- Test: `tests/unit/rpc-errors.test.ts` (create if no rpc map test exists; otherwise extend it)

**Interfaces:**
- Produces: `RPC_CODE_MAP.JB028 = "account_owns_sessions"`, `JB029 = "account_last_admin"`, `JB030 = "account_in_live_session"`; messages:
  - `account_owns_sessions`: `"You own upcoming sessions. Hand them over or cancel them before deleting your account."`
  - `account_last_admin`: `"You are the only admin. Make someone else an admin before deleting this account."`
  - `account_in_live_session`: `"You are in a live session. Delete your account after it ends."`

- [ ] **Step 1: Write the failing test**: for each of `JB028`, `JB029`, `JB030`, mapping a `{ code }` error through the existing mapper used by `failFromRpc` returns the code name and message above.
- [ ] **Step 2: Run** `npx vitest run tests/unit/rpc-errors.test.ts` — Expected: FAIL.
- [ ] **Step 3: Add** the three codes to the comment block, `RPC_CODE_MAP` and `MESSAGES`.
- [ ] **Step 4: Run** the test — Expected: PASS.
- [ ] **Step 5: Commit** `feat(errors): add account deletion error codes`.

### Task 3: `delete_account` RPC

**Files:**
- Create: `supabase/migrations/20261202000002_delete_account_rpc.sql`
- Create: `supabase/tests/064_delete_account.test.sql`
- Modify: `types/supabase.ts` (regenerated)

**Interfaces:**
- Consumes: Task 1 columns; existing triggers `refund_usage_on_cancel` and the waitlist promotion trigger; `session_lock_key(uuid)`.
- Produces: `public.delete_account(p_user_id uuid) returns text[]` — the `avatars` bucket object names to delete (e.g. `{uid}/avatar.webp`).

Body order (from the spec, in one transaction):
1. read-committed guard; `auth.uid()` null → `JB004`; `p_user_id <> auth.uid() and not is_admin()` → `JB007`.
2. Blockers: owner row in `session_hosts` on a `draft`/`scheduled`/`live` session → `JB028`; target is `admin` and no other `admin` exists → `JB029`; target has a `confirmed`/`waiting_list` row in a `live` session → `JB030`.
3. Advisory-lock every `draft`/`scheduled` session where the target has an active own row or an active guest row with `registered_by = target`, ascending id. Then set `status = 'cancelled', cancelled_at = now(), checked_in_at = null` on those rows.
4. `memberships`: `cancelled_at = now()` where `user_id = target and cancelled_at is null`.
5. Detach: `participants` (`user_id = null, anonymized_at = now()` where `user_id = target`); `memberships` (same); `session_hosts` on `completed`/`cancelled` sessions (same); `delete from session_hosts` where `user_id = target` (remaining cohost rows).
6. `update storage.objects set owner = null, owner_id = null where (owner = target or owner_id = target::text) and bucket_id <> 'avatars'`.
7. Return `array(select name from storage.objects where bucket_id = 'avatars' and name like target::text || '/%')`.

- [ ] **Step 1: Write the failing pgTAP test** `064_delete_account.test.sql` (ids `-0064-`). Fixtures: member M with a confirmed seat in a full scheduled session S1 where W is first on the waitlist and X second; M waitlisted in S2; M with a premium usage on an upcoming session S3; M with a completed past session P (checked in, in a completed match); M registered guest G in S1; M uploaded an approved gallery photo with a Storage row; M has an avatar object; host H owning a scheduled session; host H2 owning only a completed session; admin A (only admin); member L confirmed in a live session. Assertions:
  - outsider calling with M's id → `JB007`; `anon` lacks EXECUTE (`has_function_privilege`).
  - H → `JB028`; A self → `JB029`; L → `JB030`; each leaves the fixtures unchanged (row counts before = after).
  - M self-delete: returns `array['<M>/avatar.webp']`; in S1 W is now `confirmed`, X still `waiting_list`; S2 has no active row for M; G is `cancelled`; S3 usage is refunded (follow the refund assertions in the premium refunds tests); M's membership has `cancelled_at` and `anonymized_at` set and `user_id` null; P's participant row has `user_id` null, `anonymized_at` set, and its `match_players` row still exists; gallery object `owner`/`owner_id` null.
  - a second call for M succeeds and returns the same array (idempotent).
  - admin delete of a second member with an upcoming premium registration refunds via the host-cancel path (assert usage refunded).
  - H2 delete: `session_hosts` row on the completed session has `user_id` null and `anonymized_at` set.
  - after `delete from auth.users where id = M`, no row in `participants`, `memberships`, `session_hosts`, `gallery_photos`, `announcements`, `member_levels` references M.
- [ ] **Step 2: Run** `npx supabase test db` — Expected: FAIL on `064` (function missing).
- [ ] **Step 3: Write the migration** following the order above. If `postgres` lacks UPDATE on `storage.objects` in the local stack, the test in Step 1 fails on step 6: grant it explicitly in the migration rather than dropping step 6.
- [ ] **Step 4: Run** `npx supabase db reset && npx supabase test db` — Expected: all PASS.
- [ ] **Step 5: Run the race script** `scripts/test-concurrent-registration.sh` — Expected: PASS (no lock regression).
- [ ] **Step 6: Regenerate types; commit** `feat(db): add delete_account RPC`.

### Task 4: Reports keep their totals

**Files:**
- Create: `supabase/migrations/20261202000003_reports_former_members.sql`
- Create: `supabase/tests/065_reports_former_members.test.sql`

**Interfaces:**
- Consumes: `delete_account` (Task 3).
- Produces: `report_attendance`, `report_members`, `report_hosts` return one extra row when anonymized rows exist in range: `member_id`/`host_id` null, `full_name` `'Former members'` / `'Former hosts'`, other columns aggregated (sums for counts and quotas; `attendance_rate` and `avg_fill_rate` recomputed over the aggregate; timestamps `max`), ordered last. `report_revenue` uses `left join public.profiles` at the membership join. Signatures and return columns unchanged.

- [ ] **Step 1: Write the failing test**: build attendance, membership and hosting history for two members and one host, snapshot `sum()` of every numeric column of all four reports, run `delete_account` for one member and the host, assert every sum is equal, and assert the aggregate rows exist with the exact labels.
- [ ] **Step 2: Run** `npx supabase test db` — Expected: FAIL on `065`.
- [ ] **Step 3: Write the migration** with `create or replace function` for the four reports, keeping their existing authorization checks verbatim.
- [ ] **Step 4: Run** `npx supabase db reset && npx supabase test db` — Expected: all PASS.
- [ ] **Step 5: Check the reports page** renders a null id row: grep `app/(app)/admin/reports` for keys built from `member_id`/`host_id` and fall back to the label. Run `npx tsc --noEmit`.
- [ ] **Step 6: Commit** `feat(reports): keep totals after account deletion`.

### Task 5: "Former member" labels

**Files:**
- Create: `lib/participants/display-name.ts`
- Create: `tests/unit/participant-display-name.test.ts`
- Modify: `lib/dal/participants.ts:307-337`, `lib/dal/matches.ts:37-51`, `lib/dal/rotation.ts`, `lib/dal/matcher.ts`, `lib/dal/stats.ts`, `lib/dal/player-attributes.ts` (each place that falls back `profiles?.full_name ?? guest_name`, or filters guests with `guest_name is not null`)

**Interfaces:**
- Produces: `participantDisplayName(row: { fullName: string | null; guestName: string | null; anonymizedAt: string | null }): string` and `isFormerMember(row: { anonymizedAt: string | null }): boolean`.

- [ ] **Step 1: Write the failing test**: member → full name; guest → guest name; anonymized → `"Former member"`; member with null full name → existing fallback the code uses today (read it first and pin it).
- [ ] **Step 2: Run** `npx vitest run tests/unit/participant-display-name.test.ts` — Expected: FAIL.
- [ ] **Step 3: Implement** the helper, then select `anonymized_at` in each DAL query above and use the helper. Guest-only lists (`.not("guest_name", "is", null)`) already exclude former members; leave them. Former members must not be counted as guests anywhere a guest count is shown.
- [ ] **Step 4: Run** `npx vitest run && npx tsc --noEmit && npm run lint` — Expected: PASS.
- [ ] **Step 5: Commit** `feat(participants): label anonymized rows as former members`.

### Task 6: Data export

**Files:**
- Create: `lib/dal/account-export.ts`
- Create: `app/api/me/export/route.ts`
- Create: `tests/unit/account-export.test.ts`

**Interfaces:**
- Consumes: `getCurrentUser()` from `lib/dal/user.ts`, `createClient()` from `lib/supabase/server`, `createServiceClient()`.
- Produces: `buildAccountExport(userId: string): Promise<AccountExport>` where `AccountExport` has keys `account`, `profile`, `private`, `skill_level`, `participations`, `guests_registered`, `matches`, `memberships`, `gallery_uploads` (fields per spec "Data export"). Route `GET /api/me/export` → 200 JSON download, 401 `{ error: "unauthorized" }` with `Cache-Control: private, no-store` when signed out.

- [ ] **Step 1: Write the failing tests** (mock supabase clients the way `tests/unit/cron-email-route.test.ts` mocks its dependencies):
  - route returns 401 and no body data when `getCurrentUser` returns null.
  - route sets `Content-Disposition` to `attachment; filename="twogether-export-2026-12-02.json"` (freeze time) and `Cache-Control: private, no-store`.
  - `buildAccountExport` applies `.eq("user_id", userId)` to participations and memberships and `.eq("registered_by", userId)` to guests, even though the mock returns extra rows for other users when unfiltered (Review Focus 1).
  - `skill_level` is read through the service client, filtered by `user_id = userId`; no other query uses the service client.
  - output has exactly the nine top-level keys.
- [ ] **Step 2: Run** `npx vitest run tests/unit/account-export.test.ts` — Expected: FAIL.
- [ ] **Step 3: Implement** `buildAccountExport` and the route (read `node_modules/next/dist/docs/` route handler page first).
- [ ] **Step 4: Run** the tests, `npx tsc --noEmit`, `npm run lint` — Expected: PASS.
- [ ] **Step 5: Commit** `feat(account): add personal data export`.

### Task 7: `deleteAccount` server action

**Files:**
- Create: `lib/validation/account.ts`
- Create: `lib/actions/account.ts`
- Create: `tests/unit/delete-account-action.test.ts`

**Interfaces:**
- Consumes: `delete_account` RPC (Task 3), `failFromRpc`/`failFromZod`/`ok` from `lib/actions/result.ts`, `createServiceClient()`.
- Produces:
  - `deleteAccountSchema = z.object({ confirmEmail: z.string(), acknowledgeForfeit: z.boolean() })`.
  - `emailsMatch(typed: string, actual: string): boolean` (trim + case-insensitive).
  - `deleteAccount(input: { confirmEmail: string; acknowledgeForfeit: boolean }): Promise<ActionResult<null>>` — self.
  - `adminDeleteMember(input: { memberId: string; confirmEmail: string; acknowledgeForfeit: boolean }): Promise<ActionResult<null>>` — admin.
  - `finishAccountDeletion(userId: string, avatarPaths: string[]): Promise<void>` (internal: removes `avatars` objects, then `auth.admin.deleteUser`).

- [ ] **Step 1: Write the failing tests**:
  - `emailsMatch(" A@B.com ", "a@b.com")` true; `emailsMatch("a@b.co", "a@b.com")` false.
  - mismatched email → `validation` failure, RPC not called.
  - user has an active membership and `acknowledgeForfeit` false → `validation` failure, RPC not called.
  - RPC error `JB028` → failure with code `account_owns_sessions`; Storage and `deleteUser` not called.
  - success → RPC called with `p_user_id` = current user, `storage.from("avatars").remove(paths)` then `auth.admin.deleteUser(id)` in that order, then sign-out and redirect to `/?account=deleted`.
  - `deleteUser` throws → failure `unknown`; a second call with the RPC returning the same paths succeeds (Review Focus 2).
  - `adminDeleteMember` with `memberId` = current admin's id → `not_authorized` without calling the RPC.
- [ ] **Step 2: Run** `npx vitest run tests/unit/delete-account-action.test.ts` — Expected: FAIL.
- [ ] **Step 3: Implement.** Active-membership check reads the caller's own memberships through the user client (`cancelled_at is null` and not expired). The admin action reads the target's email via the service client `auth.admin.getUserById`. Read the server actions page in `node_modules/next/dist/docs/` for `redirect` inside actions.
- [ ] **Step 4: Run** tests, `npx tsc --noEmit`, `npm run lint` — Expected: PASS.
- [ ] **Step 5: Commit** `feat(account): add delete account actions`.

### Task 8: Profile page UI

**Files:**
- Create: `components/profile/account-data-section.tsx`
- Create: `components/profile/delete-account-dialog.tsx`
- Modify: `app/(app)/profile/page.tsx`
- Modify: home page or root layout notice for `?account=deleted` (find where other query-param toasts are shown; use `sonner`)

**Interfaces:**
- Consumes: `deleteAccount` (Task 7); `/api/me/export` (Task 6); membership summary from `lib/dal/memberships.ts` (quota left, expiry).
- Produces: `<AccountDataSection email={string} membership={{ quotaLeft: number; expiresAt: string | null } | null} />`.

- [ ] **Step 1: Build** "Your data" (button `Download my data` as `<a href="/api/me/export" download>`) and "Delete account" (destructive `Button` opening `Dialog`). Dialog content: what is removed, what stays anonymous, membership warning `"You have {n} sessions left on your membership, valid until {date}. Deleting your account gives them up. This can't be undone."` with a required checkbox, email field, confirm button disabled until the email matches. Blocker errors render the message from Task 2 inline. Form uses react-hook-form + `deleteAccountSchema`.
- [ ] **Step 2: Run** `npx tsc --noEmit && npm run lint && npm run build` — Expected: PASS.
- [ ] **Step 3: Commit** `feat(profile): add data export and account deletion UI`.

### Task 9: Admin delete

**Files:**
- Modify: `components/admin/member-role-table.tsx`
- Reuse: `components/profile/delete-account-dialog.tsx` (accept a `mode: "self" | "admin"` prop and the target's email/name)

**Interfaces:**
- Consumes: `adminDeleteMember` (Task 7).

- [ ] **Step 1: Add** a "Delete member" row action that opens the dialog in admin mode (type the member's email). No action on the admin's own row (Review Focus 5).
- [ ] **Step 2: Run** `npx tsc --noEmit && npm run lint` — Expected: PASS.
- [ ] **Step 3: Commit** `feat(admin): delete a member account`.

### Task 10: End-to-end and docs

**Files:**
- Create: `tests/e2e/account.spec.ts`
- Modify: `docs/superpowers/core-schema-follow-ups.md` (new section "From account deletion")

- [ ] **Step 1: Write the e2e spec** using `tests/e2e/support/fixtures.ts` and `admin.ts` helpers:
  - member downloads export: response JSON has the nine keys and `profile.full_name` equals the member's name.
  - member deletes account with the right email: lands on home with the deleted notice; signing in again with the same credentials fails.
  - host owning a scheduled session sees the `JB028` message and stays signed in.
  - admin deletes a member from the admin table: row disappears.
- [ ] **Step 2: Run** `npx playwright test tests/e2e/account.spec.ts` — Expected: PASS.
- [ ] **Step 3: Add follow-ups:** `profiles_delete_admin` policy still exists but is unused; no deletion confirmation email; no grace period.
- [ ] **Step 4: Full gate:** `npm run lint && npx tsc --noEmit && npm run test:unit && npx supabase test db && npm run test:e2e` — Expected: all PASS.
- [ ] **Step 5: Commit** `test(account): e2e for export and deletion`.
