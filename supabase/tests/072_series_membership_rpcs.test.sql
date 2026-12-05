begin;
select plan(56);

insert into auth.users (id, email) values
  ('a7120000-0000-0000-0000-000000000001', 'smr-owner@test.local'),
  ('a7120000-0000-0000-0000-000000000002', 'smr-cohost@test.local'),
  ('a7120000-0000-0000-0000-000000000003', 'smr-member@test.local'),
  ('a7120000-0000-0000-0000-000000000004', 'smr-admin@test.local'),
  ('a7120000-0000-0000-0000-000000000005', 'smr-outsider@test.local'),
  ('a7120000-0000-0000-0000-000000000006', 'smr-candidate@test.local'),
  ('a7120000-0000-0000-0000-000000000007', 'smr-candidate2@test.local');

update public.profiles set role = 'host'
 where id in ('a7120000-0000-0000-0000-000000000001', 'a7120000-0000-0000-0000-000000000002',
              'a7120000-0000-0000-0000-000000000005', 'a7120000-0000-0000-0000-000000000006',
              'a7120000-0000-0000-0000-000000000007');
update public.profiles set role = 'admin' where id = 'a7120000-0000-0000-0000-000000000004';

insert into public.session_series
  (id, title, location, first_date, start_time, end_time, max_participants, created_by)
values
  ('c7120000-0000-0000-0000-000000000001', 'Members', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7120000-0000-0000-0000-000000000001'),
  ('c7120000-0000-0000-0000-000000000002', 'Auth', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7120000-0000-0000-0000-000000000001'),
  ('c7120000-0000-0000-0000-000000000003', 'Stopped', 'GOR A',
   (now() at time zone 'Asia/Jakarta')::date + 1, '19:00', '21:00', 12,
   'a7120000-0000-0000-0000-000000000001');

insert into public.series_hosts (series_id, user_id, role) values
  ('c7120000-0000-0000-0000-000000000001', 'a7120000-0000-0000-0000-000000000002', 'cohost'),
  ('c7120000-0000-0000-0000-000000000002', 'a7120000-0000-0000-0000-000000000002', 'cohost'),
  ('c7120000-0000-0000-0000-000000000003', 'a7120000-0000-0000-0000-000000000002', 'cohost');

update public.session_series set status = 'stopped', stopped_at = now()
 where id = 'c7120000-0000-0000-0000-000000000003';

select is(public.series_generate_core('c7120000-0000-0000-0000-000000000001'), 8, 'fixture_generated');

update public.sessions set status = 'live'
 where series_id = 'c7120000-0000-0000-0000-000000000001'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 1;
update public.sessions set status = 'completed'
 where series_id = 'c7120000-0000-0000-0000-000000000001'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 8;
update public.sessions set status = 'cancelled'
 where series_id = 'c7120000-0000-0000-0000-000000000001'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 15;
update public.sessions set status = 'scheduled', registration_state = 'open'
 where series_id = 'c7120000-0000-0000-0000-000000000001'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 22;

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000001',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'add_cohost_call');
reset role;
select is(
  (select role::text from public.series_hosts
    where series_id = 'c7120000-0000-0000-0000-000000000001'
      and user_id = 'a7120000-0000-0000-0000-000000000006'),
  'cohost', 'add_cohost_series_hosts_row');
select is(
  (select count(*)::int from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and h.user_id = 'a7120000-0000-0000-0000-000000000006'
      and h.role = 'cohost' and s.status in ('draft', 'scheduled')),
  5, 'add_cohost_open_sessions');
select is(
  (select count(*)::int from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and h.user_id = 'a7120000-0000-0000-0000-000000000006'
      and s.status in ('live', 'completed', 'cancelled')),
  0, 'add_cohost_skips_closed_sessions');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000001',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'add_cohost_existing_call');
reset role;
select is(
  (select count(*)::text from public.series_hosts
    where series_id = 'c7120000-0000-0000-0000-000000000001'
      and user_id = 'a7120000-0000-0000-0000-000000000006')
  || '/' ||
  (select count(*)::text from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and h.user_id = 'a7120000-0000-0000-0000-000000000006'),
  '1/5', 'add_cohost_existing_noop');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000001',
                                     'a7120000-0000-0000-0000-000000000003') $$,
  'JB036', null, 'add_cohost_member_target_JB036');
reset role;
select is(
  (select count(*)::int from public.series_hosts
    where series_id = 'c7120000-0000-0000-0000-000000000001'
      and user_id = 'a7120000-0000-0000-0000-000000000003'),
  0, 'add_cohost_member_target_not_added');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000001',
                                        'a7120000-0000-0000-0000-000000000002') $$,
  'remove_cohost_call');
reset role;
select is(
  (select count(*)::int from public.series_hosts
    where series_id = 'c7120000-0000-0000-0000-000000000001'
      and user_id = 'a7120000-0000-0000-0000-000000000002'),
  0, 'remove_cohost_series_hosts_row');
select is(
  (select count(*)::int from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and h.user_id = 'a7120000-0000-0000-0000-000000000002'
      and s.status in ('draft', 'scheduled')),
  0, 'remove_cohost_open_sessions');
select is(
  (select count(*)::int from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and h.user_id = 'a7120000-0000-0000-0000-000000000002'
      and s.status in ('live', 'completed', 'cancelled')),
  3, 'remove_cohost_keeps_closed_sessions');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000001',
                                        'a7120000-0000-0000-0000-000000000001') $$,
  'JB035', null, 'remove_owner_JB035');
select lives_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000001',
                                        'a7120000-0000-0000-0000-000000000005') $$,
  'remove_non_member_call');
reset role;
select is(
  (select count(*)::int from public.series_hosts
    where series_id = 'c7120000-0000-0000-0000-000000000001'),
  2, 'remove_non_member_noop');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000001',
                                             'a7120000-0000-0000-0000-000000000005') $$,
  'JB035', null, 'transfer_requires_cohost');
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000001',
                                             'a7120000-0000-0000-0000-000000000001') $$,
  'JB035', null, 'transfer_to_self_refused');
select lives_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000001',
                                             'a7120000-0000-0000-0000-000000000006') $$,
  'transfer_ownership_call');
reset role;
select is(
  array(select right(user_id::text, 1) || ':' || role::text from public.series_hosts
         where series_id = 'c7120000-0000-0000-0000-000000000001' order by user_id),
  array['1:cohost', '6:owner'], 'transfer_ownership_series_hosts_swap');
select is(
  (select count(*) filter (where h.user_id = 'a7120000-0000-0000-0000-000000000006' and h.role = 'owner')::text
          || '/' ||
          count(*) filter (where h.user_id = 'a7120000-0000-0000-0000-000000000001' and h.role = 'cohost')::text
     from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and s.status in ('draft', 'scheduled')),
  '5/5', 'transfer_ownership_open_sessions_swap');
select is(
  (select count(*) filter (where h.user_id = 'a7120000-0000-0000-0000-000000000001' and h.role = 'owner')::text
          || '/' ||
          count(*) filter (where h.user_id = 'a7120000-0000-0000-0000-000000000006')::text
     from public.session_hosts h
     join public.sessions s on s.id = h.session_id
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and s.status in ('live', 'completed', 'cancelled')),
  '3/0', 'transfer_ownership_closed_sessions_kept');
select is(
  (select created_by from public.session_series where id = 'c7120000-0000-0000-0000-000000000001'),
  'a7120000-0000-0000-0000-000000000001'::uuid, 'transfer_ownership_keeps_creator');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000001',
                                             'a7120000-0000-0000-0000-000000000006') $$,
  'JB007', null, 'transfer_old_owner_loses_owner_rights');
reset role;

delete from public.sessions
 where series_id = 'c7120000-0000-0000-0000-000000000001'
   and occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 50;
delete from public.series_skips
 where series_id = 'c7120000-0000-0000-0000-000000000001';

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000006","role":"authenticated"}';
select is(public.generate_series_now('c7120000-0000-0000-0000-000000000001'), 1, 'transfer_then_generate_count');
reset role;
select is(
  (select s.created_by::text || '|' ||
          array_to_string(array(select right(h.user_id::text, 1) || ':' || h.role::text
                                  from public.session_hosts h
                                 where h.session_id = s.id order by h.user_id), ',')
     from public.sessions s
    where s.series_id = 'c7120000-0000-0000-0000-000000000001'
      and s.occurrence_date = (now() at time zone 'Asia/Jakarta')::date + 50),
  'a7120000-0000-0000-0000-000000000006|1:cohost,6:owner', 'transfer_then_generate_new_owner');

set local role authenticated;
set local request.jwt.claims = '{"role":"authenticated"}';
select throws_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000002',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'JB004', null, 'add_anon_JB004');
select throws_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000002',
                                        'a7120000-0000-0000-0000-000000000002') $$,
  'JB004', null, 'remove_anon_JB004');
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000002',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  'JB004', null, 'transfer_anon_JB004');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-0000000000ff',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'JB008', null, 'add_unknown_JB008');
select throws_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-0000000000ff',
                                        'a7120000-0000-0000-0000-000000000002') $$,
  'JB008', null, 'remove_unknown_JB008');
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-0000000000ff',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  'JB008', null, 'transfer_unknown_JB008');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000003","role":"authenticated"}';
select throws_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000002',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'JB007', null, 'add_member_JB007');
select throws_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000002',
                                        'a7120000-0000-0000-0000-000000000002') $$,
  'JB007', null, 'remove_member_JB007');
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000002',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  'JB007', null, 'transfer_member_JB007');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000005","role":"authenticated"}';
select throws_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000002',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'JB007', null, 'add_outsider_JB007');
select throws_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000002',
                                        'a7120000-0000-0000-0000-000000000002') $$,
  'JB007', null, 'remove_outsider_JB007');
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000002',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  'JB007', null, 'transfer_outsider_JB007');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000002","role":"authenticated"}';
select throws_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000002',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'JB007', null, 'add_cohost_caller_JB007');
select throws_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000002',
                                        'a7120000-0000-0000-0000-000000000002') $$,
  'JB007', null, 'remove_cohost_caller_JB007');
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000002',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  'JB007', null, 'transfer_cohost_caller_JB007');

set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000002',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'add_owner_allowed');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000004","role":"authenticated"}';
select lives_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000002',
                                     'a7120000-0000-0000-0000-000000000007') $$,
  'add_admin_allowed');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000002',
                                        'a7120000-0000-0000-0000-000000000006') $$,
  'remove_owner_allowed');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000004","role":"authenticated"}';
select lives_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000002',
                                        'a7120000-0000-0000-0000-000000000007') $$,
  'remove_admin_allowed');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select lives_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000002',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  'transfer_owner_allowed');
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000004","role":"authenticated"}';
select lives_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000002',
                                             'a7120000-0000-0000-0000-000000000001') $$,
  'transfer_admin_allowed');
reset role;
select is(
  array(select right(user_id::text, 1) || ':' || role::text from public.series_hosts
         where series_id = 'c7120000-0000-0000-0000-000000000002' order by user_id),
  array['1:owner', '2:cohost'], 'auth_matrix_final_hosts');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a7120000-0000-0000-0000-000000000001","role":"authenticated"}';
select throws_ok(
  $$ select public.add_series_cohost('c7120000-0000-0000-0000-000000000003',
                                     'a7120000-0000-0000-0000-000000000006') $$,
  'JB033', null, 'stopped_series_refused_add');
select throws_ok(
  $$ select public.remove_series_cohost('c7120000-0000-0000-0000-000000000003',
                                        'a7120000-0000-0000-0000-000000000002') $$,
  'JB033', null, 'stopped_series_refused_remove');
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000003',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  'JB033', null, 'stopped_series_refused_transfer');
reset role;

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok(
  $$ select public.transfer_series_ownership('c7120000-0000-0000-0000-000000000002',
                                             'a7120000-0000-0000-0000-000000000002') $$,
  '42501', null, 'anon_role_cannot_execute');
reset role;

select is(
  array(select f from unnest(array[
          'public.publish_series_drafts(uuid, date)',
          'public.skip_series_date(uuid, date)',
          'public.unskip_series_date(uuid, date)',
          'public.apply_series_template(uuid)',
          'public.set_series_status(uuid, public.series_status)',
          'public.stop_series(uuid)',
          'public.add_series_cohost(uuid, uuid)',
          'public.remove_series_cohost(uuid, uuid)',
          'public.transfer_series_ownership(uuid, uuid)']) f
         where has_function_privilege('authenticated', f, 'EXECUTE')),
  array[
    'public.publish_series_drafts(uuid, date)',
    'public.skip_series_date(uuid, date)',
    'public.unskip_series_date(uuid, date)',
    'public.apply_series_template(uuid)',
    'public.set_series_status(uuid, public.series_status)',
    'public.stop_series(uuid)',
    'public.add_series_cohost(uuid, uuid)',
    'public.remove_series_cohost(uuid, uuid)',
    'public.transfer_series_ownership(uuid, uuid)'],
  'grant_surface_authenticated_executes_rpcs');
select is(
  array(select r || ' ' || f
          from unnest(array['anon', 'public']) r,
               unnest(array[
                 'public.publish_series_drafts(uuid, date)',
                 'public.skip_series_date(uuid, date)',
                 'public.unskip_series_date(uuid, date)',
                 'public.apply_series_template(uuid)',
                 'public.set_series_status(uuid, public.series_status)',
                 'public.stop_series(uuid)',
                 'public.add_series_cohost(uuid, uuid)',
                 'public.remove_series_cohost(uuid, uuid)',
                 'public.transfer_series_ownership(uuid, uuid)']) f
         where has_function_privilege(r, f, 'EXECUTE')),
  array[]::text[],
  'grant_surface_anon_public_lack_rpcs');
select is(
  array(select r || ' ' || f
          from unnest(array['authenticated', 'anon', 'public']) r,
               unnest(array['public.series_require_host(uuid)',
                            'public.series_require_owner(uuid)',
                            'public.series_lock_not_stopped(uuid)']) f
         where has_function_privilege(r, f, 'EXECUTE')),
  array[]::text[],
  'grant_surface_helpers_not_client_executable');
select is(
  array(select p.proname::text from pg_proc p
         where p.pronamespace = 'public'::regnamespace
           and p.proname in ('publish_series_drafts', 'skip_series_date', 'unskip_series_date',
                             'apply_series_template', 'set_series_status', 'stop_series',
                             'add_series_cohost', 'remove_series_cohost',
                             'transfer_series_ownership', 'series_require_host',
                             'series_require_owner', 'series_lock_not_stopped')
           and p.prosecdef
           and p.proconfig @> array['search_path=public, pg_temp']
         order by p.proname),
  array['add_series_cohost', 'apply_series_template', 'publish_series_drafts',
        'remove_series_cohost', 'series_lock_not_stopped', 'series_require_host',
        'series_require_owner',
        'set_series_status', 'skip_series_date', 'stop_series',
        'transfer_series_ownership', 'unskip_series_date'],
  'grant_surface_definer_with_search_path');

select * from finish();
rollback;
