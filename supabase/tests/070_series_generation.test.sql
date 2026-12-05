begin;
select plan(76);

insert into auth.users (id, email) values
  ('a7000000-0000-0000-0000-000000000001', 'sg7-owner@test.local'),
  ('a7000000-0000-0000-0000-000000000002', 'sg7-cohost@test.local'),
  ('a7000000-0000-0000-0000-000000000003', 'sg7-demoted@test.local'),
  ('a7000000-0000-0000-0000-000000000004', 'sg7-member@test.local'),
  ('a7000000-0000-0000-0000-000000000005', 'sg7-admin@test.local'),
  ('a7000000-0000-0000-0000-000000000006', 'sg7-outsider@test.local'),
  ('a7000000-0000-0000-0000-000000000008', 'sg7-fallen-owner@test.local');

update public.profiles set role = 'host'
 where id in ('a7000000-0000-0000-0000-000000000001', 'a7000000-0000-0000-0000-000000000002',
              'a7000000-0000-0000-0000-000000000003', 'a7000000-0000-0000-0000-000000000006',
              'a7000000-0000-0000-0000-000000000008');
update public.profiles set role = 'admin' where id = 'a7000000-0000-0000-0000-000000000005';

insert into public.session_series
  (id, title, description, location, location_url, first_date, start_time, end_time,
   ends_on, price, court_count, max_participants, waitlist_capacity, created_by)
values
  ('c7000000-0000-0000-0000-000000000001', 'Weekly', 'desc', 'GOR A', 'https://maps.example/a',
   (now() at time zone 'Asia/Jakarta')::date + 1, '08:00', '10:00', null, 50000, 3, 12, 4,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000002', 'Today', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date, '00:00', '01:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000003', 'Ends 14', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00',
   (now() at time zone 'Asia/Jakarta')::date + 15, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000004', 'Ends first', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00',
   (now() at time zone 'Asia/Jakarta')::date + 1, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000005', 'Skip', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000007', 'Rolling', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000008', 'Paused', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000009', 'Stopped', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000010', 'Fallen owner', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000008'),
  ('c7000000-0000-0000-0000-000000000011', 'No owner', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000012', 'Good', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 3, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000013', 'Auth', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 2, '19:00', '21:00', null, null, 1, 12, 0,
   'a7000000-0000-0000-0000-000000000001');

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, kind, coach_count, seats_per_coach,
   court_count, max_participants, created_by)
values
  ('c7000000-0000-0000-0000-000000000006', 'Drill', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 'drilling', 2, 4, 2, 8,
   'a7000000-0000-0000-0000-000000000001');

insert into public.series_hosts (series_id, user_id, role) values
  ('c7000000-0000-0000-0000-000000000001', 'a7000000-0000-0000-0000-000000000002', 'cohost'),
  ('c7000000-0000-0000-0000-000000000001', 'a7000000-0000-0000-0000-000000000003', 'cohost'),
  ('c7000000-0000-0000-0000-000000000013', 'a7000000-0000-0000-0000-000000000002', 'cohost');

update public.profiles set role = 'member' where id = 'a7000000-0000-0000-0000-000000000003';

insert into public.series_skips (series_id, occurrence_date)
values ('c7000000-0000-0000-0000-000000000005', (now() at time zone 'Asia/Jakarta')::date + 8);

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(public.generate_series_now('c7000000-0000-0000-0000-000000000001'), 8, 'generate_creates_window');
reset role;

select is(
  array(select occurrence_date from public.sessions
         where series_id = 'c7000000-0000-0000-0000-000000000001' order by occurrence_date),
  array(select ((now() at time zone 'Asia/Jakarta')::date + 1 + 7 * k)
          from generate_series(0, 7) k
         where (now() at time zone 'Asia/Jakarta')::date + 1 + 7 * k
               <= (now() at time zone 'Asia/Jakarta')::date + 56
         order by k),
  'generate_creates_window_dates');
select is(
  (select count(*)::int from public.sessions where series_id = 'c7000000-0000-0000-0000-000000000001'),
  8, 'generator_bypasses_column_guard');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(public.generate_series_now('c7000000-0000-0000-0000-000000000001'), 0, 'generate_idempotent');
reset role;
select is(
  (select count(*)::int from public.sessions where series_id = 'c7000000-0000-0000-0000-000000000001'),
  8, 'generate_idempotent_row_count');

select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000001'
      and status = 'draft' and registration_state = 'closed'
      and created_by = 'a7000000-0000-0000-0000-000000000001'
      and title = 'Weekly' and description = 'desc'
      and location = 'GOR A' and location_url = 'https://maps.example/a'
      and price = 50000 and max_participants = 12 and waitlist_capacity = 4
      and court_count = 3 and kind = 'open_play'
      and coach_count is null and seats_per_coach is null and premium_surcharge_idr = 0
      and occurrence_date is not null),
  8, 'generated_session_shape');

select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000001'
      and starts_at = (occurrence_date + time '01:00') at time zone 'UTC'
      and ends_at = (occurrence_date + time '03:00') at time zone 'UTC'),
  8, 'generated_timezone');

select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7000000-0000-0000-0000-000000000001'
      and exists (select 1 from public.session_hosts h
                   where h.session_id = s.id
                     and h.user_id = 'a7000000-0000-0000-0000-000000000001' and h.role = 'owner')),
  8, 'generated_hosts_owner');
select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7000000-0000-0000-0000-000000000001'
      and exists (select 1 from public.session_hosts h
                   where h.session_id = s.id
                     and h.user_id = 'a7000000-0000-0000-0000-000000000002' and h.role = 'cohost')),
  8, 'generated_hosts_cohost');
select is(
  (select count(*)::int from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7000000-0000-0000-0000-000000000001'
      and h.user_id = 'a7000000-0000-0000-0000-000000000003'),
  0, 'generated_hosts_skip_demoted_cohost');
select is(
  (select count(*)::int from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7000000-0000-0000-0000-000000000001'),
  16, 'generated_hosts_total');

select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7000000-0000-0000-0000-000000000001'
      and array(select court_number from public.courts c
                 where c.session_id = s.id order by court_number) = '{1,2,3}'::int[]),
  8, 'generated_courts');
select is(
  (select count(*)::int from public.courts c
     join public.sessions s on s.id = c.session_id
    where s.series_id = 'c7000000-0000-0000-0000-000000000001' and c.status = 'idle'),
  24, 'generated_courts_idle');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(public.generate_series_now('c7000000-0000-0000-0000-000000000002'), 9, 'no_past_dates_count');
reset role;
select is(
  (select status::text from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000002'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date),
  'draft', 'no_past_dates_today_generated_as_draft');
select is(
  (select starts_at from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000002'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date),
  ((now() at time zone 'Asia/Jakarta')::date + time '00:00') at time zone 'Asia/Jakarta',
  'no_past_dates_today_starts_at');
select is(
  (select min(occurrence_date) from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000002'),
  (now() at time zone 'Asia/Jakarta')::date, 'no_past_dates_min_is_today');

select is(public.series_generate_core('c7000000-0000-0000-0000-000000000003'), 3, 'ends_on_respected_three');
select is(
  (select max(occurrence_date) from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000003'),
  (now() at time zone 'Asia/Jakarta')::date + 15, 'ends_on_respected_last_date');
select is(public.series_generate_core('c7000000-0000-0000-0000-000000000004'), 1, 'ends_on_respected_one');

select is(public.series_generate_core('c7000000-0000-0000-0000-000000000005'), 7, 'skip_respected_count');
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000005'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8),
  0, 'skip_respected');

select is(public.series_generate_core('c7000000-0000-0000-0000-000000000006'), 8, 'drilling_series_count');
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000006'
      and kind = 'drilling' and coach_count = 2 and seats_per_coach = 4
      and max_participants = 8 and court_count = 2),
  8, 'drilling_series_shape');
select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7000000-0000-0000-0000-000000000006'
      and array(select court_number from public.courts c
                 where c.session_id = s.id order by court_number) = '{1,2}'::int[]),
  8, 'drilling_series_courts');

update public.session_series
   set first_date = (now() at time zone 'Asia/Jakarta')::date - 20
 where id = 'c7000000-0000-0000-0000-000000000007';
select is(
  public.series_generate_core('c7000000-0000-0000-0000-000000000007'),
  (select count(*)::int
     from generate_series((now() at time zone 'Asia/Jakarta')::date - 20,
                          (now() at time zone 'Asia/Jakarta')::date + 56,
                          interval '7 days') g
    where g::date >= (now() at time zone 'Asia/Jakarta')::date),
  'window_rolls_count');
select is(
  (select min(occurrence_date) from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000007'),
  (now() at time zone 'Asia/Jakarta')::date + 1, 'window_rolls_first_date');
select ok(
  not exists (select 1 from public.sessions
               where series_id = 'c7000000-0000-0000-0000-000000000007'
                 and occurrence_date < (now() at time zone 'Asia/Jakarta')::date),
  'window_rolls_no_past');

update public.session_series set status = 'paused' where id = 'c7000000-0000-0000-0000-000000000008';
update public.session_series set status = 'stopped', stopped_at = now()
 where id = 'c7000000-0000-0000-0000-000000000009';
select is(public.series_generate_core('c7000000-0000-0000-0000-000000000008'), 0, 'not_active_paused_returns_zero');
select is(public.series_generate_core('c7000000-0000-0000-0000-000000000009'), 0, 'not_active_stopped_returns_zero');
select is(
  (select count(*)::int from public.sessions
    where series_id in ('c7000000-0000-0000-0000-000000000008', 'c7000000-0000-0000-0000-000000000009')),
  0, 'not_active_creates_nothing');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.generate_series_now('c7000000-0000-0000-0000-000000000008') $$,
  'JB033', null, 'generate_series_now_requires_active_paused');
select throws_ok(
  $$ select public.generate_series_now('c7000000-0000-0000-0000-000000000009') $$,
  'JB033', null, 'generate_series_now_requires_active_stopped');
reset role;
set local request.jwt.claims = '';

update public.profiles set role = 'member' where id = 'a7000000-0000-0000-0000-000000000008';
delete from public.series_hosts
 where series_id = 'c7000000-0000-0000-0000-000000000011' and role = 'owner';
update public.session_series set status = 'paused'
 where id not in ('c7000000-0000-0000-0000-000000000010');

set local role service_role;
select is(
  (select row(g.series, g.created, g.failed)::text from public.generate_all_series() g),
  '(1,0,1)', 'owner_not_host_autopauses_generate_all');
reset role;
select is(
  (select status::text from public.session_series where id = 'c7000000-0000-0000-0000-000000000010'),
  'paused', 'owner_not_host_autopauses_status');
select ok(
  (select last_error is not null and last_error_at is not null
     from public.session_series where id = 'c7000000-0000-0000-0000-000000000010'),
  'owner_not_host_autopauses_last_error');
select is(
  (select count(*)::int from public.sessions where series_id = 'c7000000-0000-0000-0000-000000000010'),
  0, 'owner_not_host_autopauses_no_sessions');

update public.session_series set status = 'active', last_error = null, last_error_at = null
 where id = 'c7000000-0000-0000-0000-000000000010';
select is(public.series_generate_core('c7000000-0000-0000-0000-000000000010'), 0, 'owner_not_host_core_returns_zero');
select ok(
  (select status = 'paused' and last_error is not null and last_error_at is not null
     from public.session_series where id = 'c7000000-0000-0000-0000-000000000010'),
  'owner_not_host_core_pauses');

update public.session_series set status = 'active' where id = 'c7000000-0000-0000-0000-000000000011';
update public.session_series set status = 'paused' where id = 'c7000000-0000-0000-0000-000000000010';
set local role service_role;
select is(
  (select row(g.series, g.created, g.failed)::text from public.generate_all_series() g),
  '(1,0,1)', 'no_owner_row_autopauses_generate_all');
reset role;
select ok(
  (select status = 'paused' and last_error is not null and last_error_at is not null
     from public.session_series where id = 'c7000000-0000-0000-0000-000000000011'),
  'no_owner_row_autopauses_status');
select is(
  (select count(*)::int from public.sessions where series_id = 'c7000000-0000-0000-0000-000000000011'),
  0, 'no_owner_row_no_sessions');

update public.session_series set status = 'active', last_error = null, last_error_at = null
 where id in ('c7000000-0000-0000-0000-000000000010', 'c7000000-0000-0000-0000-000000000012');
set local role service_role;
select is(
  (select row(g.series, g.created, g.failed)::text from public.generate_all_series() g),
  (select row(2, count(*)::int, 1)::text
     from generate_series((now() at time zone 'Asia/Jakarta')::date + 3,
                          (now() at time zone 'Asia/Jakarta')::date + 56,
                          interval '7 days') g),
  'generate_all_isolates_failures');
reset role;
select is(
  (select count(*)::int from public.sessions where series_id = 'c7000000-0000-0000-0000-000000000012'),
  8, 'generate_all_isolates_failures_good_generated');
select is(
  (select status::text from public.session_series where id = 'c7000000-0000-0000-0000-000000000012'),
  'active', 'generate_all_isolates_failures_good_active');
select is(
  (select status::text from public.session_series where id = 'c7000000-0000-0000-0000-000000000010'),
  'paused', 'generate_all_isolates_failures_bad_paused');

update public.session_series set status = 'paused';
insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('c7000000-0000-0000-0000-000000000014', 'Throws', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000015', 'Survivor', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7000000-0000-0000-0000-000000000001');

create function public._t070_courts_raise()
returns trigger
language plpgsql
as $$
begin
  if exists (select 1 from public.sessions s
              where s.id = new.session_id
                and s.series_id = 'c7000000-0000-0000-0000-000000000014') then
    raise exception 'forced court failure';
  end if;
  return new;
end;
$$;

create trigger _t070_courts_raise
before insert on public.courts
for each row execute function public._t070_courts_raise();

set local role service_role;
select is(
  (select row(g.series, g.created, g.failed)::text from public.generate_all_series() g),
  '(2,8,1)', 'generate_all_exception_counts_failed');
reset role;
select is(
  (select count(*)::int from public.sessions where series_id = 'c7000000-0000-0000-0000-000000000014'),
  0, 'generate_all_exception_rolls_back_failing_series');
select ok(
  (select status = 'active' and last_error is not null and last_error_at is not null
     from public.session_series where id = 'c7000000-0000-0000-0000-000000000014'),
  'generate_all_exception_records_error_keeps_active');
select is(
  (select count(*)::int from public.sessions where series_id = 'c7000000-0000-0000-0000-000000000015'),
  8, 'generate_all_exception_other_series_generated');

drop trigger _t070_courts_raise on public.courts;
drop function public._t070_courts_raise();

update public.session_series set status = 'active' where id = 'c7000000-0000-0000-0000-000000000013';

set local role authenticated;
set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select public.generate_series_now('c7000000-0000-0000-0000-000000000013') $$,
  'JB004', null, 'auth_anon_gets_JB004');
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.generate_series_now('c7000000-0000-0000-0000-0000000000ff') $$,
  'JB008', null, 'auth_unknown_series_JB008');
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000004","role":"authenticated"}';
select throws_ok(
  $$ select public.generate_series_now('c7000000-0000-0000-0000-000000000013') $$,
  'JB007', null, 'auth_member_JB007');
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000006","role":"authenticated"}';
select throws_ok(
  $$ select public.generate_series_now('c7000000-0000-0000-0000-000000000013') $$,
  'JB007', null, 'auth_outsider_host_JB007');
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000002","role":"authenticated"}';
select is(public.generate_series_now('c7000000-0000-0000-0000-000000000013'), 8, 'auth_cohost_succeeds');
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(public.generate_series_now('c7000000-0000-0000-0000-000000000013'), 0, 'auth_owner_succeeds');
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000005","role":"authenticated"}';
select is(public.generate_series_now('c7000000-0000-0000-0000-000000000013'), 0, 'auth_admin_succeeds');
reset role;
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7000000-0000-0000-0000-000000000013'
      and created_by = 'a7000000-0000-0000-0000-000000000001'),
  8, 'auth_cohost_call_sets_owner_as_creator');

set local request.jwt.claims = '';
insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('c7000000-0000-0000-0000-000000000016', 'Stale', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000017', 'Stale paused', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7000000-0000-0000-0000-000000000001'),
  ('c7000000-0000-0000-0000-000000000018', 'Stale fallen', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7000000-0000-0000-0000-000000000008');
update public.session_series
   set last_error = 'stale error', last_error_at = '2026-01-01 00:00+00'
 where id in ('c7000000-0000-0000-0000-000000000016', 'c7000000-0000-0000-0000-000000000017',
              'c7000000-0000-0000-0000-000000000018');
update public.session_series set status = 'paused' where id = 'c7000000-0000-0000-0000-000000000017';

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(public.generate_series_now('c7000000-0000-0000-0000-000000000016'), 8, 'stale_error_series_generates');
reset role;
set local request.jwt.claims = '';
select ok(
  (select status = 'active' and last_error is null and last_error_at is null
     from public.session_series where id = 'c7000000-0000-0000-0000-000000000016'),
  'successful_generate_clears_last_error');

select is(public.series_generate_core('c7000000-0000-0000-0000-000000000017'), 0, 'stale_paused_returns_zero');
select ok(
  (select status = 'paused' and last_error = 'stale error' and last_error_at = '2026-01-01 00:00+00'
     from public.session_series where id = 'c7000000-0000-0000-0000-000000000017'),
  'stale_paused_keeps_last_error');

select is(public.series_generate_core('c7000000-0000-0000-0000-000000000018'), 0, 'stale_fallen_owner_returns_zero');
select ok(
  (select status = 'paused'
          and last_error = 'series owner is missing or no longer holds the host or admin role'
          and last_error_at > '2026-01-01 00:00+00'
     from public.session_series where id = 'c7000000-0000-0000-0000-000000000018'),
  'stale_fallen_owner_records_new_error');

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok(
  $$ select public.generate_series_now('c7000000-0000-0000-0000-000000000013') $$,
  '42501', null, 'anon_role_cannot_execute_generate_series_now');
reset role;

select ok(not has_function_privilege('public', 'public.series_generate_core(uuid)', 'EXECUTE'),
  'public_lacks_series_generate_core');
select ok(not has_function_privilege('anon', 'public.series_generate_core(uuid)', 'EXECUTE'),
  'anon_lacks_series_generate_core');
select ok(not has_function_privilege('authenticated', 'public.series_generate_core(uuid)', 'EXECUTE'),
  'authenticated_lacks_series_generate_core');
select ok(not has_function_privilege('public', 'public.generate_all_series()', 'EXECUTE'),
  'public_lacks_generate_all_series');
select ok(not has_function_privilege('anon', 'public.generate_all_series()', 'EXECUTE'),
  'anon_lacks_generate_all_series');
select ok(not has_function_privilege('authenticated', 'public.generate_all_series()', 'EXECUTE'),
  'authenticated_lacks_generate_all_series');
select ok(has_function_privilege('service_role', 'public.generate_all_series()', 'EXECUTE'),
  'service_role_executes_generate_all_series');
select ok(not has_function_privilege('anon', 'public.generate_series_now(uuid)', 'EXECUTE'),
  'anon_lacks_generate_series_now');
select ok(not has_function_privilege('public', 'public.generate_series_now(uuid)', 'EXECUTE'),
  'public_lacks_generate_series_now');
select ok(has_function_privilege('authenticated', 'public.generate_series_now(uuid)', 'EXECUTE'),
  'authenticated_executes_generate_series_now');
select is(
  array(select p.proname::text from pg_proc p
         where p.pronamespace = 'public'::regnamespace
           and p.proname in ('series_generate_core', 'generate_series_now', 'generate_all_series')
           and p.prosecdef
           and p.proconfig @> array['search_path=public, pg_temp']
         order by p.proname),
  array['generate_all_series', 'generate_series_now', 'series_generate_core'],
  'generator_functions_definer_with_search_path');

select * from finish();
rollback;
