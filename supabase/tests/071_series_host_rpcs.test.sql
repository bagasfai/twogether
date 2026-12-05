begin;
select plan(98);

insert into auth.users (id, email) values
  ('a7110000-0000-0000-0000-000000000001', 'shr-owner@test.local'),
  ('a7110000-0000-0000-0000-000000000002', 'shr-cohost@test.local'),
  ('a7110000-0000-0000-0000-000000000003', 'shr-member@test.local'),
  ('a7110000-0000-0000-0000-000000000004', 'shr-admin@test.local'),
  ('a7110000-0000-0000-0000-000000000005', 'shr-outsider@test.local'),
  ('a7110000-0000-0000-0000-000000000006', 'shr-player@test.local');

update public.profiles set role = 'host'
 where id in ('a7110000-0000-0000-0000-000000000001', 'a7110000-0000-0000-0000-000000000002',
              'a7110000-0000-0000-0000-000000000005');
update public.profiles set role = 'admin' where id = 'a7110000-0000-0000-0000-000000000004';

insert into public.session_series
  (id, title, description, location, location_url, first_date, start_time, end_time,
   ends_on, price, court_count, max_participants, waitlist_capacity, created_by)
values
  ('c7110000-0000-0000-0000-000000000001', 'Auth', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7110000-0000-0000-0000-000000000001'),
  ('c7110000-0000-0000-0000-000000000002', 'Publish', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7110000-0000-0000-0000-000000000001'),
  ('c7110000-0000-0000-0000-000000000003', 'Skip', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00',
   (now() at time zone 'Asia/Jakarta')::date + 85, null, 1, 12, 0,
   'a7110000-0000-0000-0000-000000000001'),
  ('c7110000-0000-0000-0000-000000000004', 'Apply', 'old desc', 'GOR A', 'https://maps.example/a',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, 50000, 3, 12, 4,
   'a7110000-0000-0000-0000-000000000001'),
  ('c7110000-0000-0000-0000-000000000006', 'Status', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7110000-0000-0000-0000-000000000001'),
  ('c7110000-0000-0000-0000-000000000007', 'Stopped', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7110000-0000-0000-0000-000000000001'),
  ('c7110000-0000-0000-0000-000000000008', 'Stop', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7110000-0000-0000-0000-000000000001'),
  ('c7110000-0000-0000-0000-000000000009', 'Stop auth', null, 'GOR A', null,
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', null, null, 1, 12, 0,
   'a7110000-0000-0000-0000-000000000001');

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, kind, coach_count, seats_per_coach,
   court_count, max_participants, created_by)
values
  ('c7110000-0000-0000-0000-000000000005', 'Drill', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 'drilling', 2, 4, 2, 8,
   'a7110000-0000-0000-0000-000000000001');

insert into public.series_hosts (series_id, user_id, role)
select s.id, 'a7110000-0000-0000-0000-000000000002', 'cohost'
  from public.session_series s
 where s.id::text like 'c7110000-%';

update public.session_series set status = 'stopped', stopped_at = now()
 where id = 'c7110000-0000-0000-0000-000000000007';

select is(public.series_generate_core('c7110000-0000-0000-0000-000000000002'), 8, 'fixture_publish_generated');
select is(public.series_generate_core('c7110000-0000-0000-0000-000000000003'), 8, 'fixture_skip_generated');
select is(public.series_generate_core('c7110000-0000-0000-0000-000000000004'), 8, 'fixture_apply_generated');
select is(public.series_generate_core('c7110000-0000-0000-0000-000000000005'), 8, 'fixture_drill_generated');
select is(public.series_generate_core('c7110000-0000-0000-0000-000000000008'), 8, 'fixture_stop_generated');

update public.sessions
   set starts_at = now() - interval '2 hours', ends_at = now() - interval '1 hour'
 where series_id = 'c7110000-0000-0000-0000-000000000002'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 1;
update public.sessions set status = 'cancelled'
 where series_id = 'c7110000-0000-0000-0000-000000000002'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8;

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select is(
  (select row(p.published, p.skipped)::text
     from public.publish_series_drafts('c7110000-0000-0000-0000-000000000002',
                                       (now() at time zone 'Asia/Jakarta')::date + 15) p),
  '(1,1)', 'publish_through_date_counts');
reset role;
select is(
  (select array_agg(occurrence_date order by occurrence_date) from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000002' and status = 'scheduled'),
  array[(now() at time zone 'Asia/Jakarta')::date + 15], 'publish_through_date_limits');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(
  (select row(p.published, p.skipped)::text
     from public.publish_series_drafts('c7110000-0000-0000-0000-000000000002') p),
  '(5,1)', 'publish_marks_scheduled_open_counts');
reset role;
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000002'
      and status = 'scheduled' and registration_state = 'open'),
  6, 'publish_marks_scheduled_open');
select is(
  (select status::text || '/' || registration_state::text from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000002'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 1),
  'draft/closed', 'publish_skips_past');
select is(
  (select status::text || '/' || registration_state::text from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000002'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8),
  'cancelled/closed', 'publish_leaves_non_drafts');

set local role authenticated;
set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select * from public.publish_series_drafts('c7110000-0000-0000-0000-000000000001') $$,
  'JB004', null, 'publish_anon_JB004');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select * from public.publish_series_drafts('c7110000-0000-0000-0000-0000000000ff') $$,
  'JB008', null, 'publish_unknown_JB008');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ select * from public.publish_series_drafts('c7110000-0000-0000-0000-000000000001') $$,
  'JB007', null, 'publish_member_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok(
  $$ select * from public.publish_series_drafts('c7110000-0000-0000-0000-000000000001') $$,
  'JB007', null, 'publish_outsider_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(
  (select row(p.published, p.skipped)::text
     from public.publish_series_drafts('c7110000-0000-0000-0000-000000000001') p),
  '(0,0)', 'publish_owner_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select is(
  (select row(p.published, p.skipped)::text
     from public.publish_series_drafts('c7110000-0000-0000-0000-000000000001') p),
  '(0,0)', 'publish_cohost_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000004","role":"authenticated"}';
select is(
  (select row(p.published, p.skipped)::text
     from public.publish_series_drafts('c7110000-0000-0000-0000-000000000001') p),
  '(0,0)', 'publish_admin_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select * from public.publish_series_drafts('c7110000-0000-0000-0000-000000000007') $$,
  'JB033', null, 'publish_stopped_JB033');

set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select lives_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003',
                                    (now() at time zone 'Asia/Jakarta')::date + 8) $$,
  'skip_deletes_draft_and_records_call');
reset role;
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000003'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8),
  0, 'skip_deletes_draft');
select is(
  (select count(*)::int from public.series_skips
    where series_id = 'c7110000-0000-0000-0000-000000000003'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8
      and created_by = 'a7110000-0000-0000-0000-000000000002'),
  1, 'skip_records_date');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(public.generate_series_now('c7110000-0000-0000-0000-000000000003'), 0, 'skip_not_recreated_by_generate');
reset role;
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000003'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8),
  0, 'skip_not_recreated_row_count');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003',
                                    (now() at time zone 'Asia/Jakarta')::date + 71) $$,
  'skip_future_ungenerated_date_call');
reset role;
select is(
  (select count(*)::int from public.series_skips
    where series_id = 'c7110000-0000-0000-0000-000000000003'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 71),
  1, 'skip_future_ungenerated_date');

update public.sessions set status = 'scheduled', registration_state = 'open'
 where series_id = 'c7110000-0000-0000-0000-000000000003'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 15;
insert into public.participants (session_id, user_id, status)
select id, 'a7110000-0000-0000-0000-000000000006', 'confirmed'
  from public.sessions
 where series_id = 'c7110000-0000-0000-0000-000000000003'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 22;

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003',
                                    (now() at time zone 'Asia/Jakarta')::date + 15) $$,
  'JB034', null, 'skip_published_refused');
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003',
                                    (now() at time zone 'Asia/Jakarta')::date + 22) $$,
  'JB034', null, 'skip_draft_with_participant_refused');
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003',
                                    (now() at time zone 'Asia/Jakarta')::date + 2) $$,
  '22023', null, 'skip_date_not_on_pattern_offset');
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003',
                                    (now() at time zone 'Asia/Jakarta')::date - 6) $$,
  '22023', null, 'skip_date_not_on_pattern_before_first');
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003',
                                    (now() at time zone 'Asia/Jakarta')::date + 92) $$,
  '22023', null, 'skip_date_not_on_pattern_after_ends_on');
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000003', null) $$,
  '22023', null, 'skip_date_null');
reset role;
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000003'
      and occurrence_date in ((now() at time zone 'Asia/Jakarta')::date + 15,
                              (now() at time zone 'Asia/Jakarta')::date + 22)),
  2, 'skip_refusals_keep_sessions');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select lives_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000003',
                                      (now() at time zone 'Asia/Jakarta')::date + 8) $$,
  'unskip_call');
reset role;
select is(
  (select count(*)::int from public.series_skips
    where series_id = 'c7110000-0000-0000-0000-000000000003'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8),
  0, 'unskip_removes_record');
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000003'
      and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8),
  0, 'unskip_creates_no_session');
select is(
  (select count(*)::int from public.series_skips
    where series_id = 'c7110000-0000-0000-0000-000000000003'),
  1, 'unskip_removes_record_only');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(public.generate_series_now('c7110000-0000-0000-0000-000000000003'), 1, 'unskip_allows_regeneration');

set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000001',
                                    (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB004', null, 'skip_anon_JB004');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-0000000000ff',
                                    (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB008', null, 'skip_unknown_JB008');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000001',
                                    (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB007', null, 'skip_member_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000001',
                                    (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB007', null, 'skip_outsider_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000001',
                                    (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'skip_owner_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select lives_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000001',
                                    (now() at time zone 'Asia/Jakarta')::date + 8) $$,
  'skip_cohost_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000004","role":"authenticated"}';
select lives_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000001',
                                    (now() at time zone 'Asia/Jakarta')::date + 15) $$,
  'skip_admin_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.skip_series_date('c7110000-0000-0000-0000-000000000007',
                                    (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB033', null, 'skip_stopped_JB033');

set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000001',
                                      (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB004', null, 'unskip_anon_JB004');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-0000000000ff',
                                      (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB008', null, 'unskip_unknown_JB008');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000001',
                                      (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB007', null, 'unskip_member_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000001',
                                      (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB007', null, 'unskip_outsider_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000001',
                                      (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'unskip_owner_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select lives_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000001',
                                      (now() at time zone 'Asia/Jakarta')::date + 8) $$,
  'unskip_cohost_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000004","role":"authenticated"}';
select lives_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000001',
                                      (now() at time zone 'Asia/Jakarta')::date + 15) $$,
  'unskip_admin_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.unskip_series_date('c7110000-0000-0000-0000-000000000007',
                                      (now() at time zone 'Asia/Jakarta')::date + 1) $$,
  'JB033', null, 'unskip_stopped_JB033');
reset role;
select is(
  (select count(*)::int from public.series_skips where series_id = 'c7110000-0000-0000-0000-000000000001'),
  0, 'skip_unskip_matrix_net_zero');

insert into public.participants (session_id, user_id, status)
select id, 'a7110000-0000-0000-0000-000000000006', 'confirmed'
  from public.sessions
 where series_id = 'c7110000-0000-0000-0000-000000000004'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 1;
update public.sessions set status = 'scheduled', registration_state = 'open'
 where series_id = 'c7110000-0000-0000-0000-000000000004'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8;
update public.sessions set status = 'cancelled'
 where series_id = 'c7110000-0000-0000-0000-000000000004'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 15;

update public.session_series
   set title = 'Applied', description = 'new desc', location = 'GOR B',
       location_url = 'https://maps.example/b', price = 70000, max_participants = 16,
       waitlist_capacity = 2, court_count = 2, start_time = '18:00', end_time = '20:30'
 where id = 'c7110000-0000-0000-0000-000000000004';

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select is(
  (select row(a.updated, a.skipped)::text
     from public.apply_series_template('c7110000-0000-0000-0000-000000000004') a),
  '(5,1)', 'apply_rewrites_drafts_only_counts');
reset role;
select is(
  (select count(*)::int from public.sessions
    where series_id = 'c7110000-0000-0000-0000-000000000004'
      and status = 'draft'
      and title = 'Applied' and description = 'new desc' and location = 'GOR B'
      and location_url = 'https://maps.example/b' and price = 70000
      and max_participants = 16 and waitlist_capacity = 2 and court_count = 2
      and starts_at = (occurrence_date + time '18:00') at time zone 'Asia/Jakarta'
      and ends_at = (occurrence_date + time '20:30') at time zone 'Asia/Jakarta'),
  5, 'apply_rewrites_template_fields');
select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7110000-0000-0000-0000-000000000004'
      and s.title = 'Applied'
      and array(select court_number from public.courts c
                 where c.session_id = s.id order by court_number) = '{1,2}'::int[]),
  5, 'apply_reconciles_courts_down');
select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7110000-0000-0000-0000-000000000004'
      and s.occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 1
      and s.status = 'draft' and s.title = 'Apply' and s.court_count = 3 and s.price = 50000
      and array(select court_number from public.courts c
                 where c.session_id = s.id order by court_number) = '{1,2,3}'::int[]),
  1, 'apply_skips_draft_with_participant');
select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7110000-0000-0000-0000-000000000004'
      and s.status in ('scheduled', 'cancelled')
      and s.title = 'Apply' and s.court_count = 3 and s.location = 'GOR A'
      and s.starts_at = (s.occurrence_date + time '19:00') at time zone 'Asia/Jakarta'
      and array(select court_number from public.courts c
                 where c.session_id = s.id order by court_number) = '{1,2,3}'::int[]),
  2, 'apply_leaves_non_drafts');
select is(
  array(select occurrence_date from public.sessions
         where series_id = 'c7110000-0000-0000-0000-000000000004' order by occurrence_date),
  array(select (now() at time zone 'Asia/Jakarta')::date + 1 + 7 * k
          from generate_series(0, 7) k order by k),
  'apply_keeps_series_columns');

update public.session_series set court_count = 4
 where id = 'c7110000-0000-0000-0000-000000000004';
set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(
  (select row(a.updated, a.skipped)::text
     from public.apply_series_template('c7110000-0000-0000-0000-000000000004') a),
  '(5,1)', 'apply_again_counts');
reset role;
select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7110000-0000-0000-0000-000000000004'
      and s.title = 'Applied' and s.court_count = 4
      and array(select court_number from public.courts c
                 where c.session_id = s.id order by court_number) = '{1,2,3,4}'::int[]),
  5, 'apply_reconciles_courts_up');

update public.session_series
   set coach_count = 3, seats_per_coach = 5, max_participants = 15, court_count = 3
 where id = 'c7110000-0000-0000-0000-000000000005';
set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(
  (select row(a.updated, a.skipped)::text
     from public.apply_series_template('c7110000-0000-0000-0000-000000000005') a),
  '(8,0)', 'apply_drilling_series_counts');
reset role;
select is(
  (select count(*)::int from public.sessions s
    where s.series_id = 'c7110000-0000-0000-0000-000000000005'
      and s.kind = 'drilling' and s.coach_count = 3 and s.seats_per_coach = 5
      and s.max_participants = 15 and s.court_count = 3
      and array(select court_number from public.courts c
                 where c.session_id = s.id order by court_number) = '{1,2,3}'::int[]),
  8, 'apply_drilling_series');

set local role authenticated;
set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select * from public.apply_series_template('c7110000-0000-0000-0000-000000000001') $$,
  'JB004', null, 'apply_anon_JB004');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select * from public.apply_series_template('c7110000-0000-0000-0000-0000000000ff') $$,
  'JB008', null, 'apply_unknown_JB008');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ select * from public.apply_series_template('c7110000-0000-0000-0000-000000000001') $$,
  'JB007', null, 'apply_member_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok(
  $$ select * from public.apply_series_template('c7110000-0000-0000-0000-000000000001') $$,
  'JB007', null, 'apply_outsider_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(
  (select row(a.updated, a.skipped)::text
     from public.apply_series_template('c7110000-0000-0000-0000-000000000001') a),
  '(0,0)', 'apply_owner_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select is(
  (select row(a.updated, a.skipped)::text
     from public.apply_series_template('c7110000-0000-0000-0000-000000000001') a),
  '(0,0)', 'apply_cohost_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000004","role":"authenticated"}';
select is(
  (select row(a.updated, a.skipped)::text
     from public.apply_series_template('c7110000-0000-0000-0000-000000000001') a),
  '(0,0)', 'apply_admin_allowed');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select * from public.apply_series_template('c7110000-0000-0000-0000-000000000007') $$,
  'JB033', null, 'apply_stopped_JB033');

select lives_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'paused') $$,
  'status_pause_call');
reset role;
select is(
  (select status::text from public.session_series where id = 'c7110000-0000-0000-0000-000000000006'),
  'paused', 'status_pause');
update public.session_series set last_error = 'boom', last_error_at = now()
 where id = 'c7110000-0000-0000-0000-000000000006';
set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'active') $$,
  'status_resume_call');
reset role;
select ok(
  (select status = 'active' and last_error is null and last_error_at is null
     from public.session_series where id = 'c7110000-0000-0000-0000-000000000006'),
  'status_resume_clears_error');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'stopped') $$,
  '22023', null, 'status_stopped_value_refused');
select throws_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000007', 'active') $$,
  'JB033', null, 'status_on_stopped_series_JB033');

set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'paused') $$,
  'JB004', null, 'status_anon_JB004');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-0000000000ff', 'paused') $$,
  'JB008', null, 'status_unknown_JB008');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'paused') $$,
  'JB007', null, 'status_member_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'paused') $$,
  'JB007', null, 'status_outsider_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select throws_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'paused') $$,
  'JB007', null, 'status_cohost_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000004","role":"authenticated"}';
select lives_ok(
  $$ select public.set_series_status('c7110000-0000-0000-0000-000000000006', 'paused') $$,
  'status_admin_allowed');
reset role;
select is(
  (select status::text from public.session_series where id = 'c7110000-0000-0000-0000-000000000006'),
  'paused', 'status_admin_paused');

insert into public.participants (session_id, user_id, status)
select id, 'a7110000-0000-0000-0000-000000000006', 'confirmed'
  from public.sessions
 where series_id = 'c7110000-0000-0000-0000-000000000008'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 1;
update public.sessions set status = 'scheduled', registration_state = 'open'
 where series_id = 'c7110000-0000-0000-0000-000000000008'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8;

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select is(
  (select row(s.deleted, s.kept)::text
     from public.stop_series('c7110000-0000-0000-0000-000000000008') s),
  '(6,1)', 'stop_deletes_empty_drafts_counts');
reset role;
select is(
  (select array_agg(status::text || '@' || (occurrence_date - (now() at time zone 'Asia/Jakarta')::date)
                    order by occurrence_date)
     from public.sessions where series_id = 'c7110000-0000-0000-0000-000000000008'),
  array['draft@1', 'scheduled@8'], 'stop_deletes_empty_drafts');
select ok(
  (select status = 'stopped' and stopped_at is not null
     from public.session_series where id = 'c7110000-0000-0000-0000-000000000008'),
  'stop_sets_stopped');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select * from public.stop_series('c7110000-0000-0000-0000-000000000008') $$,
  'JB033', null, 'stop_twice_refused');
select throws_ok(
  $$ select public.generate_series_now('c7110000-0000-0000-0000-000000000008') $$,
  'JB033', null, 'generate_after_stop_is_refused');

set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select * from public.stop_series('c7110000-0000-0000-0000-000000000009') $$,
  'JB004', null, 'stop_anon_JB004');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select * from public.stop_series('c7110000-0000-0000-0000-0000000000ff') $$,
  'JB008', null, 'stop_unknown_JB008');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ select * from public.stop_series('c7110000-0000-0000-0000-000000000009') $$,
  'JB007', null, 'stop_member_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok(
  $$ select * from public.stop_series('c7110000-0000-0000-0000-000000000009') $$,
  'JB007', null, 'stop_outsider_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000002","role":"authenticated"}';
select throws_ok(
  $$ select * from public.stop_series('c7110000-0000-0000-0000-000000000009') $$,
  'JB007', null, 'stop_cohost_JB007');
set local request.jwt.claims = '{"sub":"a7110000-0000-0000-0000-000000000004","role":"authenticated"}';
select is(
  (select row(s.deleted, s.kept)::text
     from public.stop_series('c7110000-0000-0000-0000-000000000009') s),
  '(0,0)', 'stop_admin_allowed');
reset role;
select is(
  (select status::text from public.session_series where id = 'c7110000-0000-0000-0000-000000000009'),
  'stopped', 'stop_admin_stopped');

select * from finish();
rollback;
