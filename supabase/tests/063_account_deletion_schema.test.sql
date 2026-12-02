-- Covers migration 20261202000001_account_deletion_schema.sql.

begin;
select plan(21);

-- Users: 01 host/author; 02 member; 03 doomed.
insert into auth.users (id, email)
select ('000000' || lpad(n::text, 2, '0') || '-0063-0063-0063-000000000000')::uuid,
       'u' || n || '-063@test.local'
  from generate_series(1, 3) n;

update public.profiles set role = 'host'
 where id = '00000001-0063-0063-0063-000000000000';

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, waitlist_capacity,
   court_count, created_by, status, registration_state)
values
  ('a6300001-0000-0000-0000-000000000000', 'S', now() + interval '3 days',
   now() + interval '3 days 2 hours', 'GOR', 10, 3, 1,
   '00000001-0063-0063-0063-000000000000', 'scheduled', 'open');

select has_column('public', 'participants', 'anonymized_at', 'participants_has_anonymized_at');
select has_column('public', 'memberships', 'anonymized_at', 'memberships_has_anonymized_at');
select has_column('public', 'session_hosts', 'anonymized_at', 'session_hosts_has_anonymized_at');
select has_column('public', 'session_hosts', 'id', 'session_hosts_has_id');

select col_is_null('public', 'memberships', 'user_id', 'memberships_user_id_nullable');
select col_is_null('public', 'session_hosts', 'user_id', 'session_hosts_user_id_nullable');
select col_is_null('public', 'announcements', 'created_by', 'announcements_created_by_nullable');

select col_is_pk('public', 'session_hosts', 'id', 'session_hosts_pk_is_id');
select throws_ok(
  $$ insert into public.session_hosts (session_id, user_id)
     values ('a6300001-0000-0000-0000-000000000000', '00000001-0063-0063-0063-000000000000') $$,
  '23505', null, 'session_hosts_session_user_still_unique');

select lives_ok(
  $$ insert into public.participants (session_id, user_id, guest_name, status, anonymized_at)
     values ('a6300001-0000-0000-0000-000000000000', null, null, 'cancelled', now()) $$,
  'former_member_row_allowed');
select throws_ok(
  $$ insert into public.participants (session_id, user_id, guest_name, status, anonymized_at)
     values ('a6300001-0000-0000-0000-000000000000', '00000002-0063-0063-0063-000000000000', null, 'cancelled', now()) $$,
  '23514', null, 'member_with_anonymized_at_rejected');
select throws_ok(
  $$ insert into public.participants (session_id, user_id, guest_name, status)
     values ('a6300001-0000-0000-0000-000000000000', null, null, 'cancelled') $$,
  '23514', null, 'nameless_non_anonymized_row_rejected');

insert into public.announcements (id, title, body, created_by)
values ('c6300001-0000-0000-0000-000000000000', 'A', 'B', '00000003-0063-0063-0063-000000000000');
insert into public.galleries (id, title, created_by)
values ('d6300001-0000-0000-0000-000000000000', 'G', '00000001-0063-0063-0063-000000000000');
insert into public.gallery_photos (id, gallery_id, storage_path, uploaded_by)
values ('e6300001-0000-0000-0000-000000000000', 'd6300001-0000-0000-0000-000000000000',
        'p/063.jpg', '00000003-0063-0063-0063-000000000000');
insert into public.participants (id, session_id, user_id, guest_name, registered_by, status)
values ('b6300001-0000-0000-0000-000000000000', 'a6300001-0000-0000-0000-000000000000',
        null, 'Guest', '00000003-0063-0063-0063-000000000000', 'confirmed');
insert into public.member_levels (user_id, level, set_by)
values ('00000002-0063-0063-0063-000000000000', 'beginner', '00000003-0063-0063-0063-000000000000');

select lives_ok(
  $$ delete from public.profiles where id = '00000003-0063-0063-0063-000000000000' $$,
  'profile_with_authored_rows_deletes');
select is((select created_by from public.announcements where id = 'c6300001-0000-0000-0000-000000000000'),
  null, 'announcement_created_by_nulled');
select is((select uploaded_by from public.gallery_photos where id = 'e6300001-0000-0000-0000-000000000000'),
  null, 'gallery_photo_uploaded_by_nulled');
select is((select registered_by from public.participants where id = 'b6300001-0000-0000-0000-000000000000'),
  null, 'guest_registered_by_nulled');
select is((select guest_name from public.participants where id = 'b6300001-0000-0000-0000-000000000000'),
  'Guest', 'guest_name_kept');
select is((select set_by from public.member_levels where user_id = '00000002-0063-0063-0063-000000000000'),
  null, 'member_level_set_by_nulled');

select is(has_column_privilege('authenticated', 'public.participants', 'anonymized_at', 'UPDATE'),
  false, 'participants_anonymized_at_no_client_update');
select is(has_column_privilege('authenticated', 'public.memberships', 'anonymized_at', 'UPDATE'),
  false, 'memberships_anonymized_at_no_client_update');
select is(has_column_privilege('authenticated', 'public.session_hosts', 'anonymized_at', 'UPDATE'),
  false, 'session_hosts_anonymized_at_no_client_update');

select * from finish();
rollback;
