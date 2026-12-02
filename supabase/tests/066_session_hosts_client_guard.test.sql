-- Covers migration 20261202000004_session_hosts_client_guard.sql.

begin;
select plan(9);

insert into auth.users (id, email) values
  ('a6600000-0000-0000-0000-000000000001', 'shg-owner@test.local'),
  ('a6600000-0000-0000-0000-000000000002', 'shg-cohost@test.local'),
  ('a6600000-0000-0000-0000-000000000003', 'shg-newhost@test.local');

update public.profiles set role = 'host'
 where id in ('a6600000-0000-0000-0000-000000000001',
              'a6600000-0000-0000-0000-000000000002',
              'a6600000-0000-0000-0000-000000000003');

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, created_by,
   status, registration_state)
values
  ('b6600000-0000-0000-0000-000000000001', 'Guarded session',
   now() + interval '1 day', now() + interval '1 day 2 hours', 'GOR A', 8,
   'a6600000-0000-0000-0000-000000000001', 'scheduled', 'open');

insert into public.session_hosts (session_id, user_id, role) values
  ('b6600000-0000-0000-0000-000000000001',
   'a6600000-0000-0000-0000-000000000002', 'cohost');

select is(has_column_privilege('authenticated', 'public.session_hosts', 'anonymized_at', 'INSERT'),
  false, 'session_hosts_anonymized_at_no_client_insert');
select is(has_column_privilege('authenticated', 'public.session_hosts', 'id', 'INSERT'),
  false, 'session_hosts_id_no_client_insert');
select is(has_column_privilege('authenticated', 'public.session_hosts', 'user_id', 'INSERT'),
  true, 'session_hosts_user_id_client_insert_kept');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a6600000-0000-0000-0000-000000000001","role":"authenticated"}';

select throws_ok(
  $$ insert into public.session_hosts (session_id, user_id, role, anonymized_at)
     values ('b6600000-0000-0000-0000-000000000001', null, 'cohost', now()) $$,
  '42501', null, 'owner_cannot_insert_anonymized_host_row');
select throws_ok(
  $$ insert into public.session_hosts (session_id, user_id, role)
     values ('b6600000-0000-0000-0000-000000000001', null, 'cohost') $$,
  '42501', null, 'owner_cannot_insert_null_user_host_row');
select throws_ok(
  $$ update public.session_hosts set user_id = null
      where session_id = 'b6600000-0000-0000-0000-000000000001'
        and user_id = 'a6600000-0000-0000-0000-000000000001' $$,
  '42501', null, 'owner_cannot_null_own_owner_row');
select throws_ok(
  $$ update public.session_hosts set user_id = null
      where session_id = 'b6600000-0000-0000-0000-000000000001'
        and user_id = 'a6600000-0000-0000-0000-000000000002' $$,
  '42501', null, 'owner_cannot_null_cohost_row');

select lives_ok(
  $$ insert into public.session_hosts (session_id, user_id, role)
     values ('b6600000-0000-0000-0000-000000000001',
             'a6600000-0000-0000-0000-000000000003', 'cohost') $$,
  'owner_can_still_add_cohost');

reset role;
select is(
  (select count(*)::int from public.session_hosts
    where session_id = 'b6600000-0000-0000-0000-000000000001' and user_id is null),
  0, 'no_null_user_host_rows_landed');

select * from finish();
rollback;
