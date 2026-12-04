begin;
select plan(25);

select is(
  array(select p from unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p
         where has_table_privilege('anon', 'public.session_series', p)),
  '{}'::text[], 'anon_no_privilege_on_session_series');
select is(
  array(select p from unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p
         where has_table_privilege('anon', 'public.series_hosts', p)),
  '{}'::text[], 'anon_no_privilege_on_series_hosts');
select is(
  array(select p from unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p
         where has_table_privilege('anon', 'public.series_skips', p)),
  '{}'::text[], 'anon_no_privilege_on_series_skips');

select is(
  array(select p from unnest(array['INSERT', 'UPDATE', 'DELETE']) p
         where has_table_privilege('authenticated', 'public.series_hosts', p)
            or case when p = 'DELETE' then false
                    else has_any_column_privilege('authenticated', 'public.series_hosts', p) end),
  '{}'::text[], 'authenticated_no_write_on_series_hosts');
select is(
  array(select p from unnest(array['INSERT', 'UPDATE', 'DELETE']) p
         where has_table_privilege('authenticated', 'public.series_skips', p)
            or case when p = 'DELETE' then false
                    else has_any_column_privilege('authenticated', 'public.series_skips', p) end),
  '{}'::text[], 'authenticated_no_write_on_series_skips');
select ok(
  not has_table_privilege('authenticated', 'public.session_series', 'DELETE'),
  'authenticated_no_delete_on_session_series');

select is(
  array(select c from unnest(array[
          'title', 'description', 'start_time', 'end_time', 'location', 'location_url',
          'price', 'premium_surcharge_idr', 'coach_count', 'seats_per_coach',
          'court_count', 'max_participants', 'waitlist_capacity', 'ends_on']) c
         where not has_column_privilege('authenticated', 'public.session_series', c, 'UPDATE')),
  '{}'::text[], 'authenticated_update_template_columns');
select is(
  array(select c from unnest(array[
          'status', 'first_date', 'kind', 'created_by', 'weekday', 'last_error',
          'last_error_at', 'stopped_at', 'created_at', 'updated_at', 'id']) c
         where has_column_privilege('authenticated', 'public.session_series', c, 'UPDATE')),
  '{}'::text[], 'authenticated_no_update_on_control_columns');
select is(
  array(select c from unnest(array[
          'status', 'last_error', 'last_error_at', 'stopped_at']) c
         where has_column_privilege('authenticated', 'public.session_series', c, 'INSERT')),
  '{}'::text[], 'authenticated_no_insert_on_control_columns');
select ok(has_column_privilege('authenticated', 'public.session_series', 'id', 'INSERT'),
  'authenticated_insert_series_id');

select ok(has_function_privilege('authenticated', 'public.is_series_host(uuid)', 'EXECUTE'),
  'authenticated_executes_is_series_host');
select ok(has_function_privilege('authenticated', 'public.is_series_owner(uuid)', 'EXECUTE'),
  'authenticated_executes_is_series_owner');
select ok(not has_function_privilege('anon', 'public.is_series_host(uuid)', 'EXECUTE'),
  'anon_lacks_is_series_host');
select ok(not has_function_privilege('anon', 'public.is_series_owner(uuid)', 'EXECUTE'),
  'anon_lacks_is_series_owner');
select ok(not has_function_privilege('public', 'public.is_series_host(uuid)', 'EXECUTE'),
  'public_lacks_is_series_host');
select ok(not has_function_privilege('public', 'public.is_series_owner(uuid)', 'EXECUTE'),
  'public_lacks_is_series_owner');
select is(
  array(select f from unnest(array[
          'public.series_add_owner()', 'public.series_guard_cohost_role()',
          'public.sessions_series_skip_on_delete()']) f
         where has_function_privilege('anon', f, 'EXECUTE')
            or has_function_privilege('authenticated', f, 'EXECUTE')
            or has_function_privilege('public', f, 'EXECUTE')),
  '{}'::text[], 'definer_trigger_functions_not_client_executable');

insert into auth.users (id, email) values
  ('a6900000-0000-0000-0000-000000000001', 'sg-owner@test.local');

update public.profiles set role = 'host'
 where id = 'a6900000-0000-0000-0000-000000000001';

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('c6900000-0000-0000-0000-000000000001', 'Guarded series', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 2, '19:00', '21:00', 12,
   'a6900000-0000-0000-0000-000000000001'),
  ('c6900000-0000-0000-0000-000000000002', 'Other series', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 2, '19:00', '21:00', 12,
   'a6900000-0000-0000-0000-000000000001');

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, created_by,
   series_id, occurrence_date)
values
  ('b6900000-0000-0000-0000-000000000001', 'Series session',
   now() + interval '2 days', now() + interval '2 days 2 hours', 'GOR A', 12,
   'a6900000-0000-0000-0000-000000000001', 'c6900000-0000-0000-0000-000000000001',
   (now() at time zone 'Asia/Jakarta')::date + 2);

set local role authenticated;
set local request.jwt.claims = '{"sub":"a6900000-0000-0000-0000-000000000001","role":"authenticated"}';

select throws_ok(
  $$ insert into public.sessions
       (title, starts_at, ends_at, location, max_participants, created_by,
        series_id, occurrence_date)
     values ('Forged', now() + interval '9 days', now() + interval '9 days 2 hours',
             'GOR A', 12, 'a6900000-0000-0000-0000-000000000001',
             'c6900000-0000-0000-0000-000000000001',
             (now() at time zone 'Asia/Jakarta')::date + 9) $$,
  '42501', 'series columns are set by the generator only',
  'client_insert_series_columns_refused');
select throws_ok(
  $$ update public.sessions set series_id = 'c6900000-0000-0000-0000-000000000002'
      where id = 'b6900000-0000-0000-0000-000000000001' $$,
  '42501', 'series columns are set by the generator only',
  'client_update_series_id_refused');
select throws_ok(
  $$ update public.sessions set occurrence_date = occurrence_date + 7
      where id = 'b6900000-0000-0000-0000-000000000001' $$,
  '42501', 'series columns are set by the generator only',
  'client_update_occurrence_date_refused');
select lives_ok(
  $$ update public.sessions set title = 'Renamed week'
      where id = 'b6900000-0000-0000-0000-000000000001' $$,
  'client_update_title_on_series_session_allowed');

reset role;

select is(
  (select title from public.sessions where id = 'b6900000-0000-0000-0000-000000000001'),
  'Renamed week', 'client_title_update_landed');
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c6900000-0000-0000-0000-000000000001'),
  1, 'client_insert_left_no_series_row');
select lives_ok(
  $$ insert into public.sessions
       (title, starts_at, ends_at, location, max_participants, created_by,
        series_id, occurrence_date)
     values ('Generated', now() + interval '9 days', now() + interval '9 days 2 hours',
             'GOR A', 12, 'a6900000-0000-0000-0000-000000000001',
             'c6900000-0000-0000-0000-000000000001',
             (now() at time zone 'Asia/Jakarta')::date + 9) $$,
  'superuser_insert_series_columns_allowed');
select lives_ok(
  $$ update public.sessions set occurrence_date = occurrence_date + 14
      where id = 'b6900000-0000-0000-0000-000000000001' $$,
  'superuser_update_series_columns_allowed');

select * from finish();
rollback;
