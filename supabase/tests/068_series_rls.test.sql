begin;
select plan(53);

insert into auth.users (id, email) values
  ('a6800000-0000-0000-0000-000000000001', 'sr-owner@test.local'),
  ('a6800000-0000-0000-0000-000000000002', 'sr-cohost@test.local'),
  ('a6800000-0000-0000-0000-000000000003', 'sr-member@test.local'),
  ('a6800000-0000-0000-0000-000000000004', 'sr-outsider@test.local'),
  ('a6800000-0000-0000-0000-000000000005', 'sr-admin@test.local');

update public.profiles set role = 'host'
 where id in ('a6800000-0000-0000-0000-000000000001', 'a6800000-0000-0000-0000-000000000002', 'a6800000-0000-0000-0000-000000000004');
update public.profiles set role = 'admin' where id = 'a6800000-0000-0000-0000-000000000005';

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('c6800000-0000-0000-0000-000000000001', 'RLS series', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 2, '19:00', '21:00', 12, 'a6800000-0000-0000-0000-000000000001');

insert into public.series_hosts (series_id, user_id, role)
values ('c6800000-0000-0000-0000-000000000001', 'a6800000-0000-0000-0000-000000000002', 'cohost');

insert into public.series_skips (series_id, occurrence_date, created_by)
values ('c6800000-0000-0000-0000-000000000001', (now() at time zone 'Asia/Jakarta')::date + 9, 'a6800000-0000-0000-0000-000000000001');

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$ select count(*) from public.session_series $$, '42501', null, 'anon_select_session_series_refused');
select throws_ok($$ select count(*) from public.series_hosts $$, '42501', null, 'anon_select_series_hosts_refused');
select throws_ok($$ select count(*) from public.series_skips $$, '42501', null, 'anon_select_series_skips_refused');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000003","role":"authenticated"}';
select is((select count(*)::int from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 0, 'member_select_session_series');
select is((select count(*)::int from public.series_hosts where series_id = 'c6800000-0000-0000-0000-000000000001'), 0, 'member_select_series_hosts');
select is((select count(*)::int from public.series_skips where series_id = 'c6800000-0000-0000-0000-000000000001'), 0, 'member_select_series_skips');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000004","role":"authenticated"}';
select is((select count(*)::int from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 0, 'outsider_select_session_series');
select is((select count(*)::int from public.series_hosts where series_id = 'c6800000-0000-0000-0000-000000000001'), 0, 'outsider_select_series_hosts');
select is((select count(*)::int from public.series_skips where series_id = 'c6800000-0000-0000-0000-000000000001'), 0, 'outsider_select_series_skips');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000002","role":"authenticated"}';
select is((select count(*)::int from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 1, 'cohost_select_session_series');
select is((select count(*)::int from public.series_hosts where series_id = 'c6800000-0000-0000-0000-000000000001'), 2, 'cohost_select_series_hosts');
select is((select count(*)::int from public.series_skips where series_id = 'c6800000-0000-0000-0000-000000000001'), 1, 'cohost_select_series_skips');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000001","role":"authenticated"}';
select is((select count(*)::int from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 1, 'owner_select_session_series');
select is((select count(*)::int from public.series_hosts where series_id = 'c6800000-0000-0000-0000-000000000001'), 2, 'owner_select_series_hosts');
select is((select count(*)::int from public.series_skips where series_id = 'c6800000-0000-0000-0000-000000000001'), 1, 'owner_select_series_skips');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000005","role":"authenticated"}';
select is((select count(*)::int from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 1, 'admin_select_session_series');
select is((select count(*)::int from public.series_hosts where series_id = 'c6800000-0000-0000-0000-000000000001'), 2, 'admin_select_series_hosts');
select is((select count(*)::int from public.series_skips where series_id = 'c6800000-0000-0000-0000-000000000001'), 1, 'admin_select_series_skips');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants, created_by)
     values ('New', 'GOR B', (now() at time zone 'Asia/Jakarta')::date + 1,
             '19:00', '21:00', 12, 'a6800000-0000-0000-0000-000000000003') $$,
  '42501', null, 'member_insert_series_refused');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000004","role":"authenticated"}';
select lives_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants, created_by)
     values ('New', 'GOR B', (now() at time zone 'Asia/Jakarta')::date + 1,
             '19:00', '21:00', 12, 'a6800000-0000-0000-0000-000000000004') $$,
  'host_insert_own_series_allowed');
select lives_ok(
  $$ insert into public.session_series
       (id, title, location, first_date, start_time, end_time, max_participants, created_by)
     values ('c6800000-0000-0000-0000-000000000002', 'Own id', 'GOR B',
             (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
             'a6800000-0000-0000-0000-000000000004') $$,
  'host_insert_series_with_own_id_allowed');
select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants, created_by)
     values ('New', 'GOR B', (now() at time zone 'Asia/Jakarta')::date + 1,
             '19:00', '21:00', 12, 'a6800000-0000-0000-0000-000000000001') $$,
  '42501', null, 'host_insert_series_for_other_refused');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants, created_by)
     values ('New', 'GOR B', (now() at time zone 'Asia/Jakarta')::date + 1,
             '19:00', '21:00', 12, 'a6800000-0000-0000-0000-000000000001') $$,
  '42501', null, 'anon_insert_series_refused');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000001","role":"authenticated"}';
update public.session_series set title = 'Owner edit' where id = 'c6800000-0000-0000-0000-000000000001';
reset role;
select is((select title from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 'Owner edit', 'owner_update_template_applied');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000005","role":"authenticated"}';
update public.session_series set title = 'Admin edit' where id = 'c6800000-0000-0000-0000-000000000001';
reset role;
select is((select title from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 'Admin edit', 'admin_update_template_applied');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000002","role":"authenticated"}';
update public.session_series set title = 'Cohost edit' where id = 'c6800000-0000-0000-0000-000000000001';
reset role;
select is((select title from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 'Admin edit', 'cohost_update_template_filtered');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000004","role":"authenticated"}';
update public.session_series set title = 'Outsider edit' where id = 'c6800000-0000-0000-0000-000000000001';
reset role;
select is((select title from public.session_series where id = 'c6800000-0000-0000-0000-000000000001'), 'Admin edit', 'outsider_update_template_filtered');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok($$ update public.session_series set status = 'paused' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_status_refused');
select throws_ok($$ update public.session_series set first_date = first_date + 7 where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_first_date_refused');
select throws_ok($$ update public.session_series set kind = 'drilling' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_kind_refused');
select throws_ok($$ update public.session_series set created_by = 'a6800000-0000-0000-0000-000000000002' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_created_by_refused');
select throws_ok($$ update public.session_series set last_error = 'x' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_last_error_refused');
select throws_ok($$ update public.session_series set stopped_at = now() where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_stopped_at_refused');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok($$ update public.session_series set status = 'paused' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_status_refused');
select throws_ok($$ update public.session_series set first_date = first_date + 7 where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_first_date_refused');
select throws_ok($$ update public.session_series set kind = 'drilling' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_kind_refused');
select throws_ok($$ update public.session_series set created_by = 'a6800000-0000-0000-0000-000000000002' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_created_by_refused');
select throws_ok($$ update public.session_series set last_error = 'x' where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_last_error_refused');
select throws_ok($$ update public.session_series set stopped_at = now() where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_stopped_at_refused');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok($$ delete from public.session_series where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_delete_session_series_refused');
select throws_ok($$ delete from public.series_hosts where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_delete_series_hosts_refused');
select throws_ok($$ delete from public.series_skips where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_delete_series_skips_refused');
select throws_ok($$ insert into public.series_hosts (series_id, user_id, role) values ('c6800000-0000-0000-0000-000000000001', 'a6800000-0000-0000-0000-000000000004', 'cohost') $$, '42501', null, 'owner_insert_series_hosts_refused');
select throws_ok($$ update public.series_hosts set added_at = now() where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_series_hosts_refused');
select throws_ok($$ insert into public.series_skips (series_id, occurrence_date) values ('c6800000-0000-0000-0000-000000000001', (now() at time zone 'Asia/Jakarta')::date + 16) $$, '42501', null, 'owner_insert_series_skips_refused');
select throws_ok($$ update public.series_skips set created_at = now() where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'owner_update_series_skips_refused');
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a6800000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok($$ delete from public.session_series where id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_delete_session_series_refused');
select throws_ok($$ delete from public.series_hosts where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_delete_series_hosts_refused');
select throws_ok($$ delete from public.series_skips where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_delete_series_skips_refused');
select throws_ok($$ insert into public.series_hosts (series_id, user_id, role) values ('c6800000-0000-0000-0000-000000000001', 'a6800000-0000-0000-0000-000000000004', 'cohost') $$, '42501', null, 'admin_insert_series_hosts_refused');
select throws_ok($$ update public.series_hosts set added_at = now() where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_series_hosts_refused');
select throws_ok($$ insert into public.series_skips (series_id, occurrence_date) values ('c6800000-0000-0000-0000-000000000001', (now() at time zone 'Asia/Jakarta')::date + 16) $$, '42501', null, 'admin_insert_series_skips_refused');
select throws_ok($$ update public.series_skips set created_at = now() where series_id = 'c6800000-0000-0000-0000-000000000001' $$, '42501', null, 'admin_update_series_skips_refused');
reset role;

select * from finish();
rollback;
