-- Covers migration 20261202000002_delete_account_rpc.sql.
--
-- Setup runs as the superuser; RPC calls switch to `authenticated` with a
-- JWT, and assertions `reset role` first so RLS does not hide rows.

begin;
select plan(78);

-- Users: 01 host H; 02 host H2; 03 admin A; 04 member M; 05 W; 06 X;
-- 07 live player L; 08 outsider O; 09 member N; 10 Y; 11 Z; 12 and 13 admins
-- promoted later; 14 member R (late registration).
insert into auth.users (id, email)
select ('000000' || lpad(n::text, 2, '0') || '-0064-0064-0064-000000000000')::uuid,
       'u' || n || '-064@test.local'
  from generate_series(1, 17) n;

update public.profiles set role = 'member' where role = 'admin';
update public.profiles set role = 'host'
 where id in ('00000001-0064-0064-0064-000000000000', '00000002-0064-0064-0064-000000000000');
update public.profiles set role = 'admin'
 where id = '00000003-0064-0064-0064-000000000000';
update public.profiles set role = 'host' where id = '00000017-0064-0064-0064-000000000000';

-- S1 full (M confirmed, W then X then M's guest waiting); S2 (Y confirmed, M
-- then Z waiting); S3 and S4 upcoming premium; HS scheduled; LS live; P
-- completed (owned by H2).
insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, waitlist_capacity,
   court_count, created_by, status, registration_state)
select s.id::uuid, 'S', s.starts, s.starts + interval '2 hours', 'GOR', s.max_p, 5, 1,
       s.owner::uuid, s.status::public.session_status, 'open'
  from (values
    ('a6400001-0064-0000-0000-000000000000', now() + interval '3 days', 1,
     '00000001-0064-0064-0064-000000000000', 'scheduled'),
    ('a6400002-0064-0000-0000-000000000000', now() + interval '3 days', 1,
     '00000001-0064-0064-0064-000000000000', 'scheduled'),
    ('a6400003-0064-0000-0000-000000000000', now() + interval '3 days', 4,
     '00000001-0064-0064-0064-000000000000', 'scheduled'),
    ('a6400004-0064-0000-0000-000000000000', now() + interval '3 days', 4,
     '00000001-0064-0064-0064-000000000000', 'scheduled'),
    ('a6400005-0064-0000-0000-000000000000', now() + interval '5 days', 4,
     '00000001-0064-0064-0064-000000000000', 'scheduled'),
    ('a6400006-0064-0000-0000-000000000000', now() - interval '1 hour', 4,
     '00000001-0064-0064-0064-000000000000', 'live'),
    ('a6400007-0064-0000-0000-000000000000', now() - interval '3 days', 4,
     '00000002-0064-0064-0064-000000000000', 'completed'),
    ('a6400008-0064-0000-0000-000000000000', now() + interval '3 days', 4,
     '00000001-0064-0064-0064-000000000000', 'scheduled'),
    ('a6400009-0064-0000-0000-000000000000', now() + interval '4 days', 4,
     '00000001-0064-0064-0064-000000000000', 'scheduled')
  ) as s(id, starts, max_p, owner, status);

insert into public.session_hosts (session_id, user_id, role)
values ('a6400005-0064-0000-0000-000000000000', '00000002-0064-0064-0064-000000000000', 'cohost');

insert into public.participants (id, session_id, user_id, status, registered_at) values
  ('b6400101-0064-0000-0000-000000000000', 'a6400001-0064-0000-0000-000000000000',
   '00000004-0064-0064-0064-000000000000', 'confirmed', now() - interval '5 hours'),
  ('b6400102-0064-0000-0000-000000000000', 'a6400001-0064-0000-0000-000000000000',
   '00000005-0064-0064-0064-000000000000', 'waiting_list', now() - interval '4 hours'),
  ('b6400103-0064-0000-0000-000000000000', 'a6400001-0064-0000-0000-000000000000',
   '00000006-0064-0064-0064-000000000000', 'waiting_list', now() - interval '3 hours'),
  ('b6400201-0064-0000-0000-000000000000', 'a6400002-0064-0000-0000-000000000000',
   '00000010-0064-0064-0064-000000000000', 'confirmed', now() - interval '5 hours'),
  ('b6400202-0064-0000-0000-000000000000', 'a6400002-0064-0000-0000-000000000000',
   '00000004-0064-0064-0064-000000000000', 'waiting_list', now() - interval '4 hours'),
  ('b6400203-0064-0000-0000-000000000000', 'a6400002-0064-0000-0000-000000000000',
   '00000011-0064-0064-0064-000000000000', 'waiting_list', now() - interval '3 hours'),
  ('b6400601-0064-0000-0000-000000000000', 'a6400006-0064-0000-0000-000000000000',
   '00000007-0064-0064-0064-000000000000', 'confirmed', now() - interval '2 days'),
  ('b6400801-0064-0000-0000-000000000000', 'a6400008-0064-0000-0000-000000000000',
   '00000014-0064-0064-0064-000000000000', 'confirmed', now() - interval '2 days');
insert into public.participants (id, session_id, user_id, guest_name, registered_by, status, registered_at) values
  ('b6400104-0064-0000-0000-000000000000', 'a6400001-0064-0000-0000-000000000000',
   null, 'Guest', '00000004-0064-0064-0064-000000000000', 'waiting_list', now() - interval '2 hours');
insert into public.participants (id, session_id, user_id, status, registered_at, checked_in_at) values
  ('b6400701-0064-0000-0000-000000000000', 'a6400007-0064-0000-0000-000000000000',
   '00000004-0064-0064-0064-000000000000', 'confirmed', now() - interval '4 days', now() - interval '3 days');

insert into public.courts (id, session_id, court_number)
values ('c6400701-0064-0000-0000-000000000000', 'a6400007-0064-0000-0000-000000000000', 1)
on conflict (session_id, court_number) do nothing;
insert into public.matches (id, session_id, court_id, status, started_at, completed_at)
select 'd6400701-0064-0000-0000-000000000000', 'a6400007-0064-0000-0000-000000000000',
       c.id, 'completed', now() - interval '3 days', now() - interval '3 days'
  from public.courts c
 where c.session_id = 'a6400007-0064-0000-0000-000000000000' and c.court_number = 1;
insert into public.match_players (match_id, participant_id, team)
values ('d6400701-0064-0000-0000-000000000000', 'b6400701-0064-0000-0000-000000000000', 1);

insert into public.memberships
  (id, user_id, price_idr, quota_total, duration_days, refund_cutoff_hours, started_at, expires_at)
values
  ('e6400004-0064-0000-0000-000000000000', '00000004-0064-0064-0064-000000000000', 0, 5, 30, 24,
   now() - interval '1 day', now() + interval '29 days'),
  ('e6400009-0064-0000-0000-000000000000', '00000009-0064-0064-0064-000000000000', 0, 5, 30, 24,
   now() - interval '1 day', now() + interval '29 days'),
  ('e6400014-0064-0000-0000-000000000000', '00000014-0064-0064-0064-000000000000', 0, 5, 30, 24,
   now() - interval '1 day', now() + interval '29 days');

insert into public.galleries (id, session_id, title, created_by)
values ('f6400001-0064-0000-0000-000000000000', 'a6400007-0064-0000-0000-000000000000', 'G',
        '00000002-0064-0064-0064-000000000000');
insert into public.gallery_photos (id, gallery_id, storage_path, uploaded_by, status)
values ('f6400002-0064-0000-0000-000000000000', 'f6400001-0064-0000-0000-000000000000',
        'f6400001-0064-0000-0000-000000000000/photo-0064.jpg',
        '00000004-0064-0064-0064-000000000000', 'approved');
insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('gallery', 'f6400001-0064-0000-0000-000000000000/photo-0064.jpg',
   '00000004-0064-0064-0064-000000000000', '00000004-0064-0064-0064-000000000000'),
  ('avatars', '00000004-0064-0064-0064-000000000000/avatar.webp',
   '00000004-0064-0064-0064-000000000000', '00000004-0064-0064-0064-000000000000');

insert into public.announcements (id, title, body, created_by)
values ('f6400003-0064-0000-0000-000000000000', 'A', 'B', '00000004-0064-0064-0064-000000000000');
insert into public.member_levels (user_id, level, set_by)
values ('00000004-0064-0064-0064-000000000000', 'beginner', '00000003-0064-0064-0064-000000000000');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000004-0064-0064-0064-000000000000","role":"authenticated"}';
select public.register_for_session('a6400003-0064-0000-0000-000000000000') is not null as registered;
set local request.jwt.claims = '{"sub":"00000009-0064-0064-0064-000000000000","role":"authenticated"}';
select public.register_for_session('a6400004-0064-0000-0000-000000000000') is not null as registered;
reset role;

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, waitlist_capacity,
   court_count, created_by, status, registration_state)
values ('a640000a-0064-0000-0000-000000000000', 'S', now() + interval '6 days',
        now() + interval '6 days 2 hours', 'GOR', 4, 5, 1, '00000001-0064-0064-0064-000000000000', 'scheduled', 'open');
insert into public.participants (id, session_id, user_id, status, registered_at)
values ('b640000a-0064-0000-0000-000000000000', 'a640000a-0064-0000-0000-000000000000',
        '00000015-0064-0064-0064-000000000000', 'confirmed', now() - interval '1 day');

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('5e640001-0064-0000-0000-000000000000', 'SA', 'GOR', current_date + 7, '19:00', '21:00', 4, '00000015-0064-0064-0064-000000000000'),
  ('5e640002-0064-0000-0000-000000000000', 'SB', 'GOR', current_date + 7, '19:00', '21:00', 4, '00000016-0064-0064-0064-000000000000');
insert into public.series_hosts (series_id, user_id, role)
values ('5e640001-0064-0000-0000-000000000000', '00000017-0064-0064-0064-000000000000', 'cohost');

create function pg_temp.fixture_state()
returns text
language sql
as $$
  select md5(
    coalesce((select string_agg(p.id::text || p.status::text || coalesce(p.user_id::text, '-')
                                || coalesce(p.anonymized_at::text, '-')
                                || coalesce(p.cancelled_at::text, '-'), ',' order by p.id)
                from public.participants p where p.id::text like '%-0064-%'), '')
    || coalesce((select string_agg(m.id::text || coalesce(m.user_id::text, '-')
                                   || coalesce(m.cancelled_at::text, '-')
                                   || coalesce(m.anonymized_at::text, '-'), ',' order by m.id)
                   from public.memberships m where m.id::text like '%-0064-%'), '')
    || coalesce((select string_agg(h.session_id::text || coalesce(h.user_id::text, '-')
                                   || coalesce(h.anonymized_at::text, '-'), ',' order by h.session_id, h.role)
                   from public.session_hosts h where h.session_id::text like '%-0064-%'), '')
    || coalesce((select string_agg(coalesce(u.refunded_at::text, 'live'), ',' order by u.id)
                   from public.membership_usages u where u.membership_id::text like '%-0064-%'), '')
    || coalesce((select string_agg(o.name || coalesce(o.owner::text, '-') || coalesce(o.owner_id, '-'),
                                   ',' order by o.name)
                   from storage.objects o where o.name like '%0064%'), '')
  );
$$;

create table pg_temp.before as select pg_temp.fixture_state() as state;

-- ======== fixtures ========

select is(
  (select string_agg(p.user_id::text || ':' || p.status::text || ':' || p.is_premium::text
                     || ':' || (u.refunded_at is null)::text, ' ' order by p.user_id)
     from public.participants p
     join public.membership_usages u on u.participant_id = p.id
    where p.session_id in ('a6400003-0064-0000-0000-000000000000',
                           'a6400004-0064-0000-0000-000000000000')),
  '00000004-0064-0064-0064-000000000000:confirmed:true:true '
  || '00000009-0064-0064-0064-000000000000:confirmed:true:true',
  'fixtures: M and N hold a premium seat with a live usage'
);

-- ======== grant surface ========

select ok(not has_function_privilege('anon', 'public.delete_account(uuid)', 'execute'),
  'anon_cannot_execute_delete_account');
select ok(has_function_privilege('authenticated', 'public.delete_account(uuid)', 'execute'),
  'authenticated_can_execute_delete_account');

-- ======== authorization and blockers ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000008-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000004-0064-0064-0064-000000000000') $$,
  'JB007', null, 'outsider_cannot_delete_another_member');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'outsider_changes_nothing');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000001-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000001-0064-0064-0064-000000000000') $$,
  'JB028', null, 'owner_of_upcoming_session_blocked');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'owner_blocker_changes_nothing');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000003-0064-0064-0064-000000000000') $$,
  'JB029', null, 'last_admin_blocked');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'last_admin_blocker_changes_nothing');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000007-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000007-0064-0064-0064-000000000000') $$,
  'JB030', null, 'active_in_live_session_blocked');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'live_blocker_changes_nothing');

-- ======== registration that lands after the lock set was read ========

-- The lock-set read and the cancel cannot be interleaved with a second
-- session in pgTAP. A trigger stands in for the concurrent registration: when
-- R's S8 seat is cancelled it inserts an active row for R in S9, a session the
-- lock-set read did not see. The re-check after the cancels must find it.

create function pg_temp.late_own_registration()
returns trigger
language plpgsql
as $$
begin
  insert into public.participants (session_id, user_id, status, registered_at)
  values ('a6400009-0064-0000-0000-000000000000', '00000014-0064-0064-0064-000000000000',
          'confirmed', clock_timestamp());
  return null;
end;
$$;

create function pg_temp.late_guest_registration()
returns trigger
language plpgsql
as $$
begin
  insert into public.participants (session_id, guest_name, registered_by, status, registered_at)
  values ('a6400009-0064-0000-0000-000000000000', 'Late guest',
          '00000014-0064-0064-0064-000000000000', 'waiting_list', clock_timestamp());
  return null;
end;
$$;

create trigger zz_late_registration
after update on public.participants
for each row
when (new.id = 'b6400801-0064-0000-0000-000000000000' and new.status = 'cancelled')
execute function pg_temp.late_own_registration();

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000014-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000014-0064-0064-0064-000000000000') $$,
  'JB031', null, 'late_own_registration_raises_JB031');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'late_own_registration_changes_nothing');
select is(
  (select count(*)::int from public.participants where session_id = 'a6400009-0064-0000-0000-000000000000'),
  0, 'late_own_registration_rolled_back');

drop trigger zz_late_registration on public.participants;
create trigger zz_late_registration
after update on public.participants
for each row
when (new.id = 'b6400801-0064-0000-0000-000000000000' and new.status = 'cancelled')
execute function pg_temp.late_guest_registration();

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000014-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000014-0064-0064-0064-000000000000') $$,
  'JB031', null, 'late_guest_registration_raises_JB031');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'late_guest_registration_changes_nothing');
select is(
  (select count(*)::int from public.participants where session_id = 'a6400009-0064-0000-0000-000000000000'),
  0, 'late_guest_registration_rolled_back');

drop trigger zz_late_registration on public.participants;

-- The same race one step later: a registration that held R's membership rows
-- commits while the forfeit waits for them. A trigger on the forfeit update
-- stands in for it. A row in a scheduled session is caught by the re-check
-- (JB031); a row in a live session is not looked at by the re-check and is
-- caught by the guarded detach (JB030).

create function pg_temp.late_registration_at_forfeit()
returns trigger
language plpgsql
as $$
begin
  insert into public.participants (session_id, user_id, status, registered_at)
  values (current_setting('test.late_session')::uuid, '00000014-0064-0064-0064-000000000000',
          'confirmed', clock_timestamp());
  return null;
end;
$$;

create trigger zz_late_registration_at_forfeit
after update on public.memberships
for each row
when (new.id = 'e6400014-0064-0000-0000-000000000000'
      and old.cancelled_at is null and new.cancelled_at is not null)
execute function pg_temp.late_registration_at_forfeit();

set local test.late_session = 'a6400009-0064-0000-0000-000000000000';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000014-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000014-0064-0064-0064-000000000000') $$,
  'JB031', null, 'late_registration_at_forfeit_raises_JB031');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'late_registration_at_forfeit_changes_nothing');
select is(
  (select count(*)::int from public.participants where session_id = 'a6400009-0064-0000-0000-000000000000'),
  0, 'late_registration_at_forfeit_rolled_back');

set local test.late_session = 'a6400006-0064-0000-0000-000000000000';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000014-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000014-0064-0064-0064-000000000000') $$,
  'JB030', null, 'late_live_registration_caught_by_guarded_detach');
reset role;
select is(pg_temp.fixture_state(), (select state from pg_temp.before), 'late_live_registration_changes_nothing');
select is(
  (select count(*)::int from public.participants
    where session_id = 'a6400006-0064-0000-0000-000000000000'
      and user_id = '00000014-0064-0064-0064-000000000000'),
  0, 'late_live_registration_rolled_back');

drop trigger zz_late_registration_at_forfeit on public.memberships;

-- ======== member self-delete ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000004-0064-0064-0064-000000000000","role":"authenticated"}';
select is(
  public.delete_account('00000004-0064-0064-0064-000000000000'),
  array['00000004-0064-0064-0064-000000000000/avatar.webp'],
  'self_delete_returns_avatar_paths');
reset role;

select is(
  (select status::text from public.participants where id = 'b6400102-0064-0000-0000-000000000000'),
  'confirmed', 's1_first_waiter_promoted');
select is(
  (select status::text from public.participants where id = 'b6400103-0064-0000-0000-000000000000'),
  'waiting_list', 's1_second_waiter_still_waiting');
select is(
  (select status::text from public.participants where id = 'b6400104-0064-0000-0000-000000000000'),
  'cancelled', 's1_guest_registered_by_member_cancelled');
select is(
  (select status::text || ':' || (cancelled_at is not null)::text || ':' || (checked_in_at is null)::text
          || ':' || coalesce(user_id::text, '-') || ':' || (anonymized_at is not null)::text
     from public.participants where id = 'b6400101-0064-0000-0000-000000000000'),
  'cancelled:true:true:-:true', 's1_member_seat_cancelled_and_detached');

select is(
  (select status::text from public.participants where id = 'b6400202-0064-0000-0000-000000000000'),
  'cancelled', 's2_member_waitlist_row_cancelled');
select is(
  (select string_agg(user_id::text || ':' || status::text || ':'
                     || (registered_at = now() - interval '3 hours'
                         or registered_at = now() - interval '5 hours')::text,
                     ' ' order by registered_at, id)
     from public.participants
    where session_id = 'a6400002-0064-0000-0000-000000000000' and status <> 'cancelled'),
  '00000010-0064-0064-0064-000000000000:confirmed:true '
  || '00000011-0064-0064-0064-000000000000:waiting_list:true',
  's2_no_promotion_and_waitlist_order_unchanged');

select is(
  (select string_agg(coalesce(refund_reason, 'live'), ',')
     from public.membership_usages
    where membership_id = 'e6400004-0064-0000-0000-000000000000'),
  'member_cancel_before_cutoff', 's3_usage_refunded_by_member_cutoff_rule');

select is(
  (select (cancelled_at is not null)::text || ':' || (anonymized_at is not null)::text
          || ':' || coalesce(user_id::text, '-')
     from public.memberships where id = 'e6400004-0064-0000-0000-000000000000'),
  'true:true:-', 'membership_forfeited_and_detached');

select is(
  (select status::text || ':' || coalesce(user_id::text, '-') || ':' || (anonymized_at is not null)::text
          || ':' || (checked_in_at is not null)::text
     from public.participants where id = 'b6400701-0064-0000-0000-000000000000'),
  'confirmed:-:true:true', 'past_participation_detached_and_kept');
select ok(
  exists (select 1 from public.match_players
           where participant_id = 'b6400701-0064-0000-0000-000000000000'),
  'past_match_player_row_kept');

select is(
  (select coalesce(owner::text, '-') || ':' || coalesce(owner_id, '-')
     from storage.objects
    where bucket_id = 'gallery' and name = 'f6400001-0064-0000-0000-000000000000/photo-0064.jpg'),
  '-:-', 'gallery_object_owner_cleared');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000004-0064-0064-0064-000000000000","role":"authenticated"}';
select is(
  public.delete_account('00000004-0064-0064-0064-000000000000'),
  array['00000004-0064-0064-0064-000000000000/avatar.webp'],
  'second_call_succeeds_and_returns_same_paths');
reset role;

-- ======== admin deletes a member ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0064-0064-0064-000000000000","role":"authenticated"}';
select is(
  public.delete_account('00000009-0064-0064-0064-000000000000'),
  '{}'::text[],
  'admin_delete_returns_no_paths');
reset role;

select is(
  (select string_agg(coalesce(refund_reason, 'live'), ',')
     from public.membership_usages
    where membership_id = 'e6400009-0064-0000-0000-000000000000'),
  'host_cancel', 'admin_delete_refunds_via_host_cancel');

-- ======== host with only past sessions ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000002-0064-0064-0064-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.delete_account('00000002-0064-0064-0064-000000000000') $$,
  'host_of_completed_session_can_delete');
reset role;

select is(
  (select string_agg(role::text || ':' || coalesce(user_id::text, '-') || ':'
                     || (anonymized_at is not null)::text, ',')
     from public.session_hosts where session_id = 'a6400007-0064-0000-0000-000000000000'),
  'owner:-:true', 'completed_session_host_row_detached');
select ok(
  not exists (select 1 from public.session_hosts
               where user_id = '00000002-0064-0064-0064-000000000000'),
  'upcoming_cohost_row_removed');

-- ======== admin deletes and the last-admin lock ========

set local request.jwt.claims = '';
update public.profiles set role = 'admin'
 where id in ('00000012-0064-0064-0064-000000000000', '00000013-0064-0064-0064-000000000000');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0064-0064-0064-000000000000","role":"authenticated"}';
select is(
  public.delete_account('00000012-0064-0064-0064-000000000000'),
  '{}'::text[],
  'admin_deletes_another_admin');
reset role;
select is(
  (select role::text from public.profiles where id = '00000012-0064-0064-0064-000000000000'),
  'member', 'deleted_admin_demoted');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0064-0064-0064-000000000000","role":"authenticated"}';
select is(
  public.delete_account('00000012-0064-0064-0064-000000000000'),
  '{}'::text[],
  'admin_delete_retry_succeeds');
reset role;
select is(
  (select role::text from public.profiles where id = '00000012-0064-0064-0064-000000000000'),
  'member', 'admin_delete_retry_keeps_member_role');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000013-0064-0064-0064-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.delete_account('00000013-0064-0064-0064-000000000000') $$,
  'admin_self_delete_with_another_admin_left');
reset role;
select is(
  (select role::text from public.profiles where id = '00000013-0064-0064-0064-000000000000'),
  'member', 'admin_self_delete_demotes');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000003-0064-0064-0064-000000000000') $$,
  'JB029', null, 'remaining_admin_is_last_admin_again');
reset role;
select is(
  (select role::text from public.profiles where id = '00000003-0064-0064-0064-000000000000'),
  'admin', 'last_admin_blocker_keeps_admin_role');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000017-0064-0064-0064-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.delete_account('00000017-0064-0064-0064-000000000000') $$,
  'delete_allowed_series_cohost');
reset role;
delete from auth.users where id = '00000017-0064-0064-0064-000000000000';
select is(
  (select count(*)::int from public.series_hosts where user_id = '00000017-0064-0064-0064-000000000000'),
  0, 'series_cohost_row_gone');
select is(
  (select count(*)::int from public.series_hosts where series_id = '5e640001-0064-0000-0000-000000000000' and role = 'owner'),
  1, 'series_keeps_owner_after_cohost_delete');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000015-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000015-0064-0064-0064-000000000000') $$,
  'JB032', null, 'delete_blocked_active_series_owner');
reset role;
select is(
  (select status::text from public.participants where id = 'b640000a-0064-0000-0000-000000000000'),
  'confirmed', 'jb032_before_other_changes');
select is(
  (select user_id::text from public.participants where id = 'b640000a-0064-0000-0000-000000000000'),
  '00000015-0064-0064-0064-000000000000', 'jb032_keeps_registration_user');
select is(
  (select count(*)::int from public.series_hosts where series_id = '5e640001-0064-0000-0000-000000000000' and user_id = '00000015-0064-0064-0064-000000000000' and role = 'owner'),
  1, 'jb032_keeps_series_owner_row');
select is(
  (select created_by::text from public.session_series where id = '5e640001-0064-0000-0000-000000000000'),
  '00000015-0064-0064-0064-000000000000', 'jb032_keeps_series_created_by');
select ok(
  exists (select 1 from public.profiles where id = '00000015-0064-0064-0064-000000000000'),
  'jb032_keeps_profile');

update public.session_series set status = 'paused' where id = '5e640001-0064-0000-0000-000000000000';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000015-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000015-0064-0064-0064-000000000000') $$,
  'JB032', null, 'delete_blocked_paused_series_owner');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000016-0064-0064-0064-000000000000') $$,
  'JB032', null, 'admin_delete_hits_same_blocker');
reset role;
update public.session_series set status = 'stopped' where id = '5e640002-0064-0000-0000-000000000000';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0064-0064-0064-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.delete_account('00000016-0064-0064-0064-000000000000') $$,
  'admin_delete_allowed_after_stop');
reset role;

update public.session_series set status = 'stopped' where id = '5e640001-0064-0000-0000-000000000000';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000015-0064-0064-0064-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.delete_account('00000015-0064-0064-0064-000000000000') $$,
  'delete_allowed_after_stop');
reset role;
delete from auth.users where id = '00000015-0064-0064-0064-000000000000';
select is(
  (select created_by::text from public.session_series where id = '5e640001-0064-0000-0000-000000000000'),
  null, 'series_created_by_null_after_delete');
select is(
  (select count(*)::int from public.series_hosts where user_id = '00000015-0064-0064-0064-000000000000'),
  0, 'series_owner_row_gone_after_delete');

set local request.jwt.claims = '';
insert into auth.users (id, email)
values ('00000018-0064-0064-0064-000000000000', 'u18-064@test.local');
update public.profiles set role = 'host' where id = '00000018-0064-0064-0064-000000000000';
insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('5e640003-0064-0000-0000-000000000000', 'SC', 'GOR', current_date + 7, '19:00', '21:00', 4, '00000018-0064-0064-0064-000000000000');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000018-0064-0064-0064-000000000000","role":"authenticated"}';
select cmp_ok(public.generate_series_now('5e640003-0064-0000-0000-000000000000'), '>', 0,
  'generated_series_creates_drafts');
reset role;
select ok(
  exists (select 1
            from public.session_hosts h
            join public.sessions s on s.id = h.session_id
           where s.series_id = '5e640003-0064-0000-0000-000000000000'
             and s.status = 'draft'
             and h.user_id = '00000018-0064-0064-0064-000000000000'
             and h.role = 'owner'),
  'generated_series_owner_owns_drafts');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000018-0064-0064-0064-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.delete_account('00000018-0064-0064-0064-000000000000') $$,
  'JB032', null, 'delete_blocked_series_owner_with_generated_drafts');
select lives_ok(
  $$ select public.stop_series('5e640003-0064-0000-0000-000000000000') $$,
  'stop_series_with_generated_drafts');
select lives_ok(
  $$ select public.delete_account('00000018-0064-0064-0064-000000000000') $$,
  'delete_allowed_after_stopping_generated_series');
reset role;

-- ======== auth delete leaves no reference ========

select lives_ok(
  $$ delete from auth.users where id = '00000004-0064-0064-0064-000000000000' $$,
  'auth_user_delete_succeeds');

select is(
  (select count(*)::int from public.participants
    where '00000004-0064-0064-0064-000000000000' in (user_id, registered_by, added_by, paid_by_user_id)),
  0, 'no_participants_reference');
select is(
  (select count(*)::int from public.memberships
    where '00000004-0064-0064-0064-000000000000' in (user_id, activated_by)),
  0, 'no_memberships_reference');
select is(
  (select count(*)::int from public.session_hosts
    where user_id = '00000004-0064-0064-0064-000000000000'),
  0, 'no_session_hosts_reference');
select is(
  (select count(*)::int from public.gallery_photos
    where '00000004-0064-0064-0064-000000000000' in (uploaded_by, reviewed_by)),
  0, 'no_gallery_photos_reference');
select is(
  (select count(*)::int from public.announcements
    where created_by = '00000004-0064-0064-0064-000000000000'),
  0, 'no_announcements_reference');
select is(
  (select count(*)::int from public.member_levels
    where '00000004-0064-0064-0064-000000000000' in (user_id, set_by)),
  0, 'no_member_levels_reference');

select is(
  (select count(*)::int from public.participants
    where id in ('b6400101-0064-0000-0000-000000000000', 'b6400202-0064-0000-0000-000000000000',
                 'b6400701-0064-0000-0000-000000000000')),
  3, 'detached_participant_rows_survive_auth_delete');
select ok(
  exists (select 1 from public.memberships where id = 'e6400004-0064-0000-0000-000000000000'),
  'detached_membership_survives_auth_delete');

select * from finish();
rollback;
