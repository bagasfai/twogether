-- Covers migration 20261130000002_transfer_active_match_guard.sql.

begin;
select plan(7);

-- Users: 01 host; 02 member A (holder); 03 member B; 04 target T1;
-- 05 member C; 06 target T2; 07 member E (no match); 08 target T3.
insert into auth.users (id, email)
select ('000000' || lpad(n::text, 2, '0') || '-0062-0062-0062-000000000000')::uuid,
       'u' || n || '-062@test.local'
  from generate_series(1, 8) n;

update public.profiles set role = 'host'
 where id = '00000001-0062-0062-0062-000000000000';

-- S1 and S2 are live but start tomorrow, so the member path is open.
insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, waitlist_capacity,
   court_count, kind, coach_count, seats_per_coach, created_by, status, registration_state)
select s.id::uuid, 'S', now() + interval '1 day', now() + interval '1 day 2 hours', 'GOR',
       6, 3, 1, 'drilling', 1, 6, '00000001-0062-0062-0062-000000000000', 'live', 'open'
  from (values
    ('a6200001-0000-0000-0000-000000000000'),
    ('a6200002-0000-0000-0000-000000000000')
  ) as s(id);

insert into public.courts (id, session_id, court_number) values
  ('c6200001-0000-0000-0000-000000000000', 'a6200001-0000-0000-0000-000000000000', 1),
  ('c6200002-0000-0000-0000-000000000000', 'a6200002-0000-0000-0000-000000000000', 1);

insert into public.participants
  (id, session_id, user_id, status, registered_at, checked_in_at) values
  ('b6200001-0000-0000-0000-000000000000', 'a6200001-0000-0000-0000-000000000000', '00000002-0062-0062-0062-000000000000', 'confirmed', now() - interval '5 hours', now()),
  ('b6200002-0000-0000-0000-000000000000', 'a6200001-0000-0000-0000-000000000000', '00000003-0062-0062-0062-000000000000', 'confirmed', now() - interval '5 hours', now()),
  ('b6200003-0000-0000-0000-000000000000', 'a6200001-0000-0000-0000-000000000000', '00000005-0062-0062-0062-000000000000', 'confirmed', now() - interval '5 hours', now()),
  ('b6200004-0000-0000-0000-000000000000', 'a6200001-0000-0000-0000-000000000000', '00000007-0062-0062-0062-000000000000', 'confirmed', now() - interval '5 hours', now()),
  ('b6200005-0000-0000-0000-000000000000', 'a6200002-0000-0000-0000-000000000000', '00000002-0062-0062-0062-000000000000', 'confirmed', now() - interval '5 hours', now()),
  ('b6200006-0000-0000-0000-000000000000', 'a6200002-0000-0000-0000-000000000000', '00000003-0062-0062-0062-000000000000', 'confirmed', now() - interval '5 hours', now());

-- M1 scheduled (A, B) on S1; M2 in progress (A, B) on S2; M3 completed (C) on S1.
insert into public.matches (id, session_id, court_id, status, started_at, completed_at) values
  ('d6200001-0000-0000-0000-000000000000', 'a6200001-0000-0000-0000-000000000000', null, 'scheduled', null, null),
  ('d6200002-0000-0000-0000-000000000000', 'a6200002-0000-0000-0000-000000000000', 'c6200002-0000-0000-0000-000000000000', 'in_progress', now(), null),
  ('d6200003-0000-0000-0000-000000000000', 'a6200001-0000-0000-0000-000000000000', 'c6200001-0000-0000-0000-000000000000', 'completed', now() - interval '1 hour', now());

insert into public.match_players (match_id, participant_id, team) values
  ('d6200001-0000-0000-0000-000000000000', 'b6200001-0000-0000-0000-000000000000', 1),
  ('d6200001-0000-0000-0000-000000000000', 'b6200002-0000-0000-0000-000000000000', 2),
  ('d6200002-0000-0000-0000-000000000000', 'b6200005-0000-0000-0000-000000000000', 1),
  ('d6200002-0000-0000-0000-000000000000', 'b6200006-0000-0000-0000-000000000000', 2),
  ('d6200003-0000-0000-0000-000000000000', 'b6200003-0000-0000-0000-000000000000', 1);

-- ======== blocked: holder in a scheduled or in-progress match ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000001-0062-0062-0062-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.transfer_participation('b6200001-0000-0000-0000-000000000000', '00000004-0062-0062-0062-000000000000') $$,
  'JB027', null, 'host_transfer_of_holder_in_scheduled_match_gets_JB027');
select throws_ok(
  $$ select public.transfer_participation('b6200005-0000-0000-0000-000000000000', '00000004-0062-0062-0062-000000000000') $$,
  'JB027', null, 'host_transfer_of_holder_in_in_progress_match_gets_JB027');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000002-0062-0062-0062-000000000000","role":"authenticated"}';
select throws_ok(
  $$ select public.transfer_participation('b6200001-0000-0000-0000-000000000000', '00000004-0062-0062-0062-000000000000') $$,
  'JB027', null, 'member_transfer_of_own_seat_in_scheduled_match_gets_JB027');
reset role;

select results_eq(
  $$ select status::text, replaced_by is null from public.participants
      where id in ('b6200001-0000-0000-0000-000000000000', 'b6200005-0000-0000-0000-000000000000')
      order by id $$,
  $$ values ('confirmed', true), ('confirmed', true) $$,
  'blocked_transfers_leave_the_seats_untouched');

-- ======== allowed ========

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000001-0062-0062-0062-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.transfer_participation('b6200003-0000-0000-0000-000000000000', '00000006-0062-0062-0062-000000000000') $$,
  'host_transfer_of_holder_in_completed_match_only_succeeds');
select lives_ok(
  $$ select public.transfer_participation('b6200004-0000-0000-0000-000000000000', '00000008-0062-0062-0062-000000000000') $$,
  'host_transfer_of_seat_not_in_the_active_match_succeeds');
reset role;

update public.matches set status = 'cancelled'
 where id = 'd6200001-0000-0000-0000-000000000000';

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000001-0062-0062-0062-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.transfer_participation('b6200001-0000-0000-0000-000000000000', '00000004-0062-0062-0062-000000000000') $$,
  'host_transfer_of_holder_in_cancelled_match_succeeds');
reset role;

select * from finish();
rollback;
