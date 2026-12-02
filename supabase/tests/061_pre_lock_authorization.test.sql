-- Covers migration 20261130000001_pre_lock_authorization.sql.

begin;
select plan(7);

-- Users: 01 host; 02 admin; 03 seat owner; 04 outsider; 05 target.
insert into auth.users (id, email)
select ('000000' || lpad(n::text, 2, '0') || '-0061-0061-0061-000000000000')::uuid,
       'u' || n || '-061@test.local'
  from generate_series(1, 5) n;

update public.profiles set role = 'host'
 where id = '00000001-0061-0061-0061-000000000000';
update public.profiles set role = 'admin'
 where id = '00000002-0061-0061-0061-000000000000';

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, waitlist_capacity,
   court_count, kind, coach_count, seats_per_coach, created_by, status, registration_state)
values
  ('a6100001-0000-0000-0000-000000000000', 'S', now() + interval '3 days',
   now() + interval '3 days 2 hours', 'GOR', 2, 3, 1, 'drilling', 1, 2,
   '00000001-0061-0061-0061-000000000000', 'scheduled', 'open');

insert into public.participants (id, session_id, user_id, status, registered_at) values
  ('b6100001-0000-0000-0000-000000000000', 'a6100001-0000-0000-0000-000000000000',
   '00000003-0061-0061-0061-000000000000', 'confirmed', now() - interval '5 hours');
insert into public.participants (id, session_id, user_id, guest_name, registered_by, status, registered_at) values
  ('b6100002-0000-0000-0000-000000000000', 'a6100001-0000-0000-0000-000000000000',
   null, 'Guest', '00000003-0061-0061-0061-000000000000', 'confirmed', now() - interval '4 hours');

-- ======== adjust_session_capacity ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000004-0061-0061-0061-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.adjust_session_capacity(gen_random_uuid(), 2) $$,
  'JB007', null, 'capacity_non_host_on_missing_session_gets_JB007');
select throws_ok(
  $$ select public.adjust_session_capacity('a6100001-0000-0000-0000-000000000000', 2) $$,
  'JB007', null, 'capacity_non_host_on_existing_session_gets_JB007');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000002-0061-0061-0061-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.adjust_session_capacity(gen_random_uuid(), 2) $$,
  'JB008', null, 'capacity_admin_on_missing_session_gets_JB008');
reset role;

-- ======== transfer_participation ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000004-0061-0061-0061-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.transfer_participation(gen_random_uuid(), '00000005-0061-0061-0061-000000000000') $$,
  'JB008', null, 'transfer_missing_seat_gets_JB008');
select throws_ok(
  $$ select public.transfer_participation('b6100001-0000-0000-0000-000000000000', '00000005-0061-0061-0061-000000000000') $$,
  'JB007', null, 'transfer_non_owner_on_member_seat_gets_JB007');
select throws_ok(
  $$ select public.transfer_participation('b6100002-0000-0000-0000-000000000000', '00000005-0061-0061-0061-000000000000') $$,
  'JB007', null, 'transfer_non_host_on_guest_seat_gets_JB007');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000003-0061-0061-0061-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.transfer_participation('b6100001-0000-0000-0000-000000000000', '00000005-0061-0061-0061-000000000000') $$,
  'transfer_owner_hands_over_own_seat');
reset role;

select * from finish();
rollback;
