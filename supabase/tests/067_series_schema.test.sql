begin;
select plan(21);

insert into auth.users (id, email) values
  ('a6700000-0000-0000-0000-000000000001', 'ss-owner@test.local'),
  ('a6700000-0000-0000-0000-000000000002', 'ss-cohost@test.local'),
  ('a6700000-0000-0000-0000-000000000003', 'ss-member@test.local'),
  ('a6700000-0000-0000-0000-000000000004', 'ss-admin@test.local');

update public.profiles set role = 'host'
 where id in ('a6700000-0000-0000-0000-000000000001',
              'a6700000-0000-0000-0000-000000000002');
update public.profiles set role = 'admin'
 where id = 'a6700000-0000-0000-0000-000000000004';

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('c6700000-0000-0000-0000-000000000001', 'Weekly open play', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 3, '19:00', '21:00', 12,
   'a6700000-0000-0000-0000-000000000001');

select is(
  (select status::text from public.session_series
    where id = 'c6700000-0000-0000-0000-000000000001'),
  'active', 'series_defaults_status');

select is(
  (select weekday::int from public.session_series
    where id = 'c6700000-0000-0000-0000-000000000001'),
  extract(isodow from (now() at time zone 'Asia/Jakarta')::date + 3)::int,
  'series_defaults_weekday');

select is(
  (select array_agg(user_id) from public.series_hosts
    where series_id = 'c6700000-0000-0000-0000-000000000001' and role = 'owner'),
  array['a6700000-0000-0000-0000-000000000001']::uuid[],
  'series_owner_row_trigger');

select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants, created_by)
     values ('Bad', 'GOR A', (now() at time zone 'Asia/Jakarta')::date + 1,
             '21:00', '21:00', 12, 'a6700000-0000-0000-0000-000000000001') $$,
  '23514', null, 'series_end_before_start_rejected');

select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, ends_on, max_participants, created_by)
     values ('Bad', 'GOR A', (now() at time zone 'Asia/Jakarta')::date + 7,
             '19:00', '21:00', (now() at time zone 'Asia/Jakarta')::date + 6, 12,
             'a6700000-0000-0000-0000-000000000001') $$,
  '23514', null, 'series_ends_on_before_first_date_rejected');

select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants, created_by)
     values ('Bad', 'GOR A', (now() at time zone 'Asia/Jakarta')::date - 1,
             '19:00', '21:00', 12, 'a6700000-0000-0000-0000-000000000001') $$,
  '23514', null, 'series_first_date_in_past_rejected');

select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants,
        kind, created_by)
     values ('Bad', 'GOR A', (now() at time zone 'Asia/Jakarta')::date + 1,
             '19:00', '21:00', 12, 'drilling', 'a6700000-0000-0000-0000-000000000001') $$,
  '23514', null, 'series_drilling_shape_rejected');

select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants,
        premium_surcharge_idr, created_by)
     values ('Bad', 'GOR A', (now() at time zone 'Asia/Jakarta')::date + 1,
             '19:00', '21:00', 12, 5000, 'a6700000-0000-0000-0000-000000000001') $$,
  '23514', null, 'series_open_play_surcharge_rejected');

select throws_ok(
  $$ insert into public.session_series
       (title, location, first_date, start_time, end_time, max_participants,
        price, created_by)
     values ('Bad', 'GOR A', (now() at time zone 'Asia/Jakarta')::date + 1,
             '19:00', '21:00', 12, -1, 'a6700000-0000-0000-0000-000000000001') $$,
  '23514', null, 'series_negative_price_rejected');

select throws_ok(
  $$ insert into public.series_hosts (series_id, user_id, role)
     values ('c6700000-0000-0000-0000-000000000001',
             'a6700000-0000-0000-0000-000000000003', 'cohost') $$,
  'JB036', null, 'series_cohost_must_be_host_or_admin');

select lives_ok(
  $$ insert into public.series_hosts (series_id, user_id, role)
     values ('c6700000-0000-0000-0000-000000000001',
             'a6700000-0000-0000-0000-000000000002', 'cohost') $$,
  'series_cohost_host_allowed');

select lives_ok(
  $$ insert into public.series_hosts (series_id, user_id, role)
     values ('c6700000-0000-0000-0000-000000000001',
             'a6700000-0000-0000-0000-000000000004', 'cohost') $$,
  'series_cohost_admin_allowed');

select throws_ok(
  $$ insert into public.sessions
       (title, starts_at, ends_at, location, max_participants, created_by, series_id)
     values ('Pair', now() + interval '1 day', now() + interval '1 day 2 hours',
             'GOR A', 12, 'a6700000-0000-0000-0000-000000000001',
             'c6700000-0000-0000-0000-000000000001') $$,
  '23514', null, 'session_series_pair_check');

select lives_ok(
  $$ insert into public.sessions
       (id, title, starts_at, ends_at, location, max_participants, created_by)
     values ('b6700000-0000-0000-0000-000000000001', 'Plain one',
             now() + interval '1 day', now() + interval '1 day 2 hours',
             'GOR A', 12, 'a6700000-0000-0000-0000-000000000001'),
            ('b6700000-0000-0000-0000-000000000002', 'Plain two',
             now() + interval '1 day', now() + interval '1 day 2 hours',
             'GOR A', 12, 'a6700000-0000-0000-0000-000000000001') $$,
  'session_series_pair_both_null_ok');

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, created_by,
   series_id, occurrence_date)
values
  ('b6700000-0000-0000-0000-000000000003', 'Series week',
   now() + interval '3 days', now() + interval '3 days 2 hours', 'GOR A', 12,
   'a6700000-0000-0000-0000-000000000001', 'c6700000-0000-0000-0000-000000000001',
   (now() at time zone 'Asia/Jakarta')::date + 3);

select throws_ok(
  $$ insert into public.sessions
       (title, starts_at, ends_at, location, max_participants, created_by,
        series_id, occurrence_date)
     values ('Series dup', now() + interval '3 days', now() + interval '3 days 2 hours',
             'GOR A', 12, 'a6700000-0000-0000-0000-000000000001',
             'c6700000-0000-0000-0000-000000000001',
             (now() at time zone 'Asia/Jakarta')::date + 3) $$,
  '23505', null, 'session_series_unique_key');

select is(
  (select count(*)::int from public.sessions
    where id in ('b6700000-0000-0000-0000-000000000001',
                 'b6700000-0000-0000-0000-000000000002')
      and series_id is null),
  2, 'session_series_unique_key_ignores_null_series');

select throws_ok(
  $$ delete from public.session_series
      where id = 'c6700000-0000-0000-0000-000000000001' $$,
  '23503', null, 'series_restrict_delete');

delete from public.sessions where id = 'b6700000-0000-0000-0000-000000000003';
delete from public.sessions where id = 'b6700000-0000-0000-0000-000000000001';

select is(
  (select array_agg(occurrence_date) from public.series_skips
    where series_id = 'c6700000-0000-0000-0000-000000000001'),
  array[(now() at time zone 'Asia/Jakarta')::date + 3],
  'session_delete_writes_skip');

select is(
  (select count(*)::int from public.series_skips),
  (select count(*)::int from public.series_skips
    where series_id = 'c6700000-0000-0000-0000-000000000001'),
  'session_delete_normal_writes_no_skip');

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, created_by,
   series_id, occurrence_date)
values
  ('b6700000-0000-0000-0000-000000000004', 'Series week again',
   now() + interval '3 days', now() + interval '3 days 2 hours', 'GOR A', 12,
   'a6700000-0000-0000-0000-000000000001', 'c6700000-0000-0000-0000-000000000001',
   (now() at time zone 'Asia/Jakarta')::date + 3);

select lives_ok(
  $$ delete from public.sessions where id = 'b6700000-0000-0000-0000-000000000004' $$,
  'session_delete_skip_conflict_do_nothing');

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants,
   created_by, updated_at)
values
  ('c6700000-0000-0000-0000-000000000002', 'Stale', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a6700000-0000-0000-0000-000000000001', '2000-01-01');

update public.session_series set title = 'Fresh'
 where id = 'c6700000-0000-0000-0000-000000000002';

select is(
  (select updated_at from public.session_series
    where id = 'c6700000-0000-0000-0000-000000000002'),
  now(), 'series_updated_at');

select * from finish();
rollback;
