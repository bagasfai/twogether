# Account deletion and data export

Full design (project). Status: draft, awaiting approval (builder check done).

## Why

Members can't remove their account or see what the platform stores about them. Indonesia's
personal data protection law (UU PDP 27/2022) gives data subjects both rights, and the app
stores phone numbers, gender and full names. Today the only delete path is an admin deleting a
profile row, and that path is both too destructive and broken:

- The `auth.users -> profiles` cascade wipes `participants`, `memberships`,
  `profiles_private`, `member_levels`, `email_outbox` and `session_hosts`. Revenue and
  attendance reports change after the fact and premium payment records disappear.
- Four FKs to `profiles` have no `on delete` action, so the delete fails with a bare FK error
  for anyone who authored an announcement, uploaded a gallery photo, registered a guest or set a
  skill level: `announcements.created_by` (also `not null`), `gallery_photos.uploaded_by`,
  `participants.registered_by`, `member_levels.set_by`.
- Deleting a confirmed participant row doesn't change its status, so the waitlist promotion
  trigger never fires and the seat stays empty.

## Goals

1. A signed-in member can download everything the platform stores about them as one JSON file.
2. A signed-in member can delete their own account, immediately and irreversibly.
3. After deletion, no personal data about them remains: no login, no profile, no phone, no
   gender, no name, no avatar, no row that can be linked back to them.
4. History stays correct: past sessions, match results, attendance and revenue reports keep
   their counts and totals. Their past participation becomes anonymous ("Former member").
5. Upcoming registrations are cancelled through the normal path, so waitlist promotion and
   premium refunds run exactly as for any cancellation.
6. Admin deletion of a member uses the same path and gets the same guarantees.

## Non-goals

- A grace period or undo. Deletion is immediate (decided).
- A "your account was deleted" email.
- Export in formats other than JSON (CSV, PDF).
- Export or delete for guests (they have no login).
- Deleting gallery photos the member uploaded. They are kept, with the uploader cleared
  (decided).

## Anti-goals

- A deleted member's data can still be recovered from a "soft-deleted" row. That is not deletion.
- A report total changes because someone deleted their account.
- A seat freed by a deletion is not offered to the waitlist.
- Deletion is reachable without a deliberate confirmation step.

## Decisions (from the conversation)

| Question | Decision |
|---|---|
| History | Anonymize, keep reports and payment records correct |
| Active premium membership with credits left | Member may forfeit it after an explicit warning |
| Timing | Immediate |
| Gallery photos they uploaded | Keep, uploader set to null |
| Approach | A: detach history from the person, then delete the login (below) |
| Skill level in the export | Include it (read with the service client for that field only) |
| Per-member reports (attendance, members) | One aggregate "Former members" row keeps totals unchanged |
| Host history on completed/cancelled sessions | Detach like participants, shown as "Former host" |

## Approaches

**A. Detach history, then delete the login (chosen).** Before `auth.admin.deleteUser`, an RPC
sets `user_id = null` on the member's history rows (participants, memberships) and marks them
`anonymized_at`. The cascade then removes only personal rows. Real deletion under UU PDP;
member lists, the leaderboard and the ten `profiles` queries in `lib/` need no change. Costs: a
revenue-report join changes to a left join, the participants `member_xor_guest` check gains a
third case, and screens that label `user_id is null` rows as guests must label anonymized rows
"Former member" instead.

**B. Tombstone profile (rejected).** Drop the `profiles -> auth.users` cascade, keep the profile
as "Former member" with a `deleted_at`. Every report works unchanged, but every member list,
leaderboard, admin page and search must filter `deleted_at` (a missed filter shows a ghost
member), and the per-person id across match history keeps the data pseudonymous rather than
anonymous.

**C. Keep the login, ban it, scrub the email (rejected).** Login identities, metadata and the
row itself stay in `auth.users`. Not deletion.

## Design

### Schema migration

1. `participants`:
   - add `anonymized_at timestamptz` (nullable).
   - replace `participants_member_xor_guest` with three valid cases:
     member (`user_id` set, `guest_name` null, `anonymized_at` null), guest (`user_id` null,
     `guest_name` set, `anonymized_at` null), former member (`user_id` null, `guest_name` null,
     `anonymized_at` set).
   - `registered_by` FK becomes `on delete set null`. A guest row whose registering member was
     deleted keeps its `guest_name`.
2. `memberships`: `user_id` becomes nullable, FK becomes `on delete set null`; add
   `anonymized_at timestamptz`.
3. `announcements.created_by`: drop `not null`, FK `on delete set null`.
4. `gallery_photos.uploaded_by`: FK `on delete set null`.
5. `member_levels.set_by`: FK `on delete set null`.
6. `session_hosts`: the primary key is `(session_id, user_id)`, which can't hold a null. Add a
   surrogate `id uuid primary key default gen_random_uuid()`, keep `unique (session_id, user_id)`
   so existing `on conflict` targets still work, make `user_id` nullable with FK
   `on delete set null`, and add `anonymized_at timestamptz`. Check every RPC and query that
   joins `session_hosts` on `user_id`; `is_session_host` is unaffected because a null never
   equals `auth.uid()`.
7. Grants: `anonymized_at` gets no client UPDATE grant on either table (the existing column-grant
   pins stay; add negatives for the new column).

### RPC `delete_account(p_user_id uuid)`

`security definer`, `set search_path = public, pg_temp`, read-committed guard like the other
RPCs. Callable by `authenticated`; allowed when `p_user_id = auth.uid()` or `is_admin()`.
Authorization is checked before any lock (same rule as `20261130000001_pre_lock_authorization`).
EXECUTE revoked from `public` and `anon`.

In one transaction:

1. **Blockers** (raise, change nothing). New error codes after the current highest `JB0xx`,
   mapped in `lib/errors/rpc.ts`:
   - user is `owner` in `session_hosts` of a session with status `draft`, `scheduled` or `live`
     ("hand over or cancel your sessions first").
   - user is the last remaining `admin`.
   - user has an active registration in a `live` session (they are on court now; deleting
     mid-session would pull them out of the checked-in pool and possibly a match).
2. **Cancel upcoming registrations.** For each `confirmed`/`waiting_list` row of the user in a
   `draft`/`scheduled` session, take the session advisory lock (sessions in id order, to keep
   lock order deterministic) and set `status = 'cancelled'`, `cancelled_at = now()`,
   `checked_in_at = null`, same as `cancel_registration`. The existing status-change triggers
   then run promotion and `refund_usage_on_cancel`. Guest rows the user registered in those
   sessions are cancelled the same way (the member brought them and is responsible for them).
3. **Forfeit memberships.** Set `cancelled_at = now()` on any membership of the user that isn't
   cancelled yet.
4. **Detach history.** `participants`: `user_id = null`, `anonymized_at = now()` for every
   remaining row of the user. `memberships`: `user_id = null`, `anonymized_at = now()`.
   `session_hosts` rows on `completed`/`cancelled` sessions: `user_id = null`,
   `anonymized_at = now()` (cohost rows on upcoming sessions are deleted; owner rows there are
   a blocker).
   `membership_usages` and `match_players` hang off `participant_id` / `membership_id`, so they
   stay linked and reports keep their counts.
5. Clear `owner` / `owner_id` on the user's `storage.objects` rows that are kept (gallery
   photos), so the kept files can't be linked back to them. (Builder's call during design
   review.)
6. Return the list of Storage object paths to delete (the avatar under `avatars/{user_id}/`).

Step order matters: cancellations run while `user_id` still identifies the rows, so triggers and
refunds behave exactly as for a normal cancel.

### Server action `deleteAccount`

`lib/actions/account.ts`:

1. Validate input with zod: the typed confirmation must equal the user's email
   (case-insensitive), and `acknowledgeMembershipForfeit` must be true when the user has an
   active membership.
2. Call `delete_account(auth.uid())` with the user's own client (RLS-scoped session).
3. Delete the returned Storage objects with the service client.
4. `auth.admin.deleteUser(userId)` with the service client. The cascade removes `profiles`,
   `profiles_private`, `member_levels`, `email_outbox` and any `session_hosts` rows not handled
   by the RPC (see "Reports and labels").
5. Sign out and redirect to the home page with a "your account was deleted" notice.

If step 3 or 4 fails after step 2 committed, the user's history is already detached and the
action returns an error. Calling it again is safe: step 2 finds nothing to cancel or detach.

Admin delete is new UI: no admin delete action exists today (`app/(app)/admin/page.tsx` has
only `MemberRoleTable`, and `profiles_delete_admin` is unused by the app). Add a "Delete member"
action to `MemberRoleTable` with the same confirmation dialog (typing the member's email),
calling an admin server action that runs the same RPC with the member's id, then steps 3-4.
Keep `profiles_delete_admin` as is.

Refund behaviour differs by caller: `refund_usage_on_cancel` treats an admin-initiated cancel as
a host cancel (always refunds) and a self-delete with the member cutoff (and drilling confirmed
cancels never refund). Both outcomes are acceptable here because the membership is forfeited in
step 3 straight after, so a refunded credit is never usable. Tests cover both callers.

### Data export

`GET /api/me/export` route handler (a file download, so a route handler rather than a server
action). It reads with the user's own Supabase client. RLS alone is not enough: for hosts and
admins it returns other people's rows in `participants` and `memberships`, so every query
filters explicitly on `user_id = me` (or `registered_by = me`). Response: `Content-Disposition: attachment; filename="twogether-export-YYYY-MM-DD.json"`,
`Cache-Control: private, no-store`. 401 when signed out.

Contents:

- `account`: email, created_at, last sign-in.
- `profile`: full name, gender, avatar URL, email-reminder setting, role.
- `private`: phone.
- `skill_level`: read with the service client, filtered to the caller's own id, because
  `member_levels` RLS hides a member's own row on purpose (`20261026000001_skill_levels.sql`).
  This is the only service-client read in the export.
- `participations`: every row with `user_id = me` (session title/date/venue, status,
  registered_at, cancelled_at, checked_in_at, paid_at, no_show_at).
- `guests_registered`: guest rows with `registered_by = me`.
- `matches`: matches they played in, with score/result.
- `memberships` with their `membership_usages`.
- `gallery_uploads`: photo URLs and review status.

### UI

On `app/(app)/profile/page.tsx`, below the profile form:

- **Your data** section: "Download my data" button that links to `/api/me/export`.
- **Delete account** danger section: opens a dialog that lists what happens, shows the
  membership forfeit warning (credits left, expiry) when relevant, and requires typing the
  email. Blocker errors show as a clear message with what to do next.

Copy is i18n'd through `messages/` like the rest of the app.

### Reports and labels

- `report_revenue` (`20261104000002_report_revenue.sql:105`): inner join to `profiles` becomes
  a left join, so anonymized memberships keep counting toward premium revenue.
- `report_attendance` and `report_members` are per-member and join `profiles`
  (`report_attendance.sql:58`, `report_members.sql:78,95`). Add one aggregate row,
  "Former members", that sums anonymized rows, so report totals stay unchanged.
- `report_hosts`: same treatment, one "Former hosts" aggregate row over anonymized
  `session_hosts` rows. Session detail pages show "Former host" for them.
- Every place that treats `user_id is null` as a guest must check `anonymized_at` first and label
  the row "Former member": host roster, session participant lists, match views, attendance and
  member reports, `match_stats`, leaderboard. `match_stats` and the leaderboard already exclude
  `user_id is null`; former members stay excluded there.

## Testing

- pgTAP (`supabase/tests/`):
  - each blocker raises its code and changes nothing.
  - upcoming confirmed registration is cancelled and the first waitlisted member is promoted.
  - premium usage on an upcoming session is refunded, then the membership is forfeited and
    anonymized.
  - past participations are detached with `anonymized_at` set; attendance, members, hosts and
    revenue report totals are identical before and after the deletion.
  - refunds for an upcoming premium registration, once for a self-delete and once for an admin
    delete.
  - host rows on past sessions are detached; owner of an upcoming session is blocked.
  - kept gallery objects have `owner`/`owner_id` cleared.
  - the new check constraint rejects invalid combinations.
  - grant surface: `delete_account` not executable by `anon`/`public`; a member can't delete
    another member; no client UPDATE grant on `anonymized_at`.
  - after deleting the auth user, no row references the user id.
- Vitest: zod schema for the confirmation; export payload shape.
- Playwright: export downloads JSON for the signed-in user; deleting an account signs the user
  out and they can't sign in again; a host owning an upcoming session sees the blocker message.
- Regenerate `types/supabase.ts` after the migration.

## Left to the builder

- Exact error codes, message keys and copy.
- How the "Former member" label is shared across components (one helper is expected).
- Whether the export queries go through existing `lib/dal/` functions or new ones.
- Dialog composition with shadcn primitives.
