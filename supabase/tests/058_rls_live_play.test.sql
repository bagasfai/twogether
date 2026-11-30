begin;
select plan(16);

insert into auth.users (id, email) values
  ('a5800000-0000-0000-0000-000000000001', 'lp-host@test.local'),
  ('a5800000-0000-0000-0000-000000000002', 'lp-member1@test.local'),
  ('a5800000-0000-0000-0000-000000000003', 'lp-member2@test.local');

update public.profiles set role = 'host'
 where id = 'a5800000-0000-0000-0000-000000000001';

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, created_by,
   status, registration_state)
values
  ('b5800000-0000-0000-0000-000000000001', 'Public live-play session',
   now() + interval '1 day', now() + interval '1 day 2 hours', 'GOR A', 8,
   'a5800000-0000-0000-0000-000000000001', 'scheduled', 'open'),
  ('b5800000-0000-0000-0000-000000000002', 'Draft live-play session',
   now() + interval '2 days', now() + interval '2 days 2 hours', 'GOR B', 8,
   'a5800000-0000-0000-0000-000000000001', 'draft', 'closed');

insert into public.participants
  (id, session_id, user_id, guest_name, status, consented_at, checked_in_at)
values
  ('c5800000-0000-0000-0000-000000000001', 'b5800000-0000-0000-0000-000000000001',
   'a5800000-0000-0000-0000-000000000002', null, 'confirmed', now(), now()),
  ('c5800000-0000-0000-0000-000000000002', 'b5800000-0000-0000-0000-000000000001',
   'a5800000-0000-0000-0000-000000000003', null, 'confirmed', now(), now()),
  ('c5800000-0000-0000-0000-000000000003', 'b5800000-0000-0000-0000-000000000001',
   null, 'Tamu', 'confirmed', null, now()),
  ('c5800000-0000-0000-0000-000000000011', 'b5800000-0000-0000-0000-000000000002',
   'a5800000-0000-0000-0000-000000000002', null, 'confirmed', now(), now()),
  ('c5800000-0000-0000-0000-000000000012', 'b5800000-0000-0000-0000-000000000002',
   'a5800000-0000-0000-0000-000000000003', null, 'confirmed', now(), now());

insert into public.courts (id, session_id, court_number) values
  ('d5800000-0000-0000-0000-000000000001', 'b5800000-0000-0000-0000-000000000001', 1),
  ('d5800000-0000-0000-0000-000000000002', 'b5800000-0000-0000-0000-000000000002', 1);

insert into public.matches (id, session_id, queue_position) values
  ('e5800000-0000-0000-0000-000000000001', 'b5800000-0000-0000-0000-000000000001', 1),
  ('e5800000-0000-0000-0000-000000000002', 'b5800000-0000-0000-0000-000000000002', 1);

insert into public.match_players (match_id, participant_id, team) values
  ('e5800000-0000-0000-0000-000000000001', 'c5800000-0000-0000-0000-000000000001', 1),
  ('e5800000-0000-0000-0000-000000000001', 'c5800000-0000-0000-0000-000000000002', 2),
  ('e5800000-0000-0000-0000-000000000002', 'c5800000-0000-0000-0000-000000000011', 1),
  ('e5800000-0000-0000-0000-000000000002', 'c5800000-0000-0000-0000-000000000012', 2);

set local role authenticated;

-- host
set local request.jwt.claims = '{"sub":"a5800000-0000-0000-0000-000000000001","role":"authenticated"}';

select is(
  (select count(*)::int from public.courts
    where session_id = 'b5800000-0000-0000-0000-000000000002'),
  1,
  'the host sees the courts of their draft session'
);

select lives_ok(
  $$ insert into public.guest_attributes (participant_id, gender, level)
     values ('c5800000-0000-0000-0000-000000000003', 'male', 'beginner') $$,
  'a host can set a guest''s attributes'
);
select is(
  (select level::text from public.guest_attributes
    where participant_id = 'c5800000-0000-0000-0000-000000000003'),
  'beginner',
  'the guest attribute row landed'
);

-- member
set local request.jwt.claims = '{"sub":"a5800000-0000-0000-0000-000000000002","role":"authenticated"}';

select is(
  (select count(*)::int from public.courts
    where session_id = 'b5800000-0000-0000-0000-000000000002'),
  0,
  'a member cannot see the courts of a draft session'
);
select is(
  (select count(*)::int from public.matches
    where session_id = 'b5800000-0000-0000-0000-000000000002'),
  0,
  'a member cannot see the matches of a draft session'
);
select is(
  (select count(*)::int from public.match_players
    where match_id = 'e5800000-0000-0000-0000-000000000002'),
  0,
  'a member cannot see the lineup of a draft session match'
);
select is(
  (select count(*)::int from public.match_players
    where match_id = 'e5800000-0000-0000-0000-000000000001'),
  2,
  'a member can see the lineup of a public session match'
);

select throws_ok(
  $$ insert into public.matches (session_id, queue_position)
     values ('b5800000-0000-0000-0000-000000000001', 2) $$,
  '42501',
  null,
  'a member cannot create a match'
);

update public.matches set queue_position = 99
 where id = 'e5800000-0000-0000-0000-000000000001';
update public.participants set checked_in_at = null
 where id = 'c5800000-0000-0000-0000-000000000002';
update public.guest_attributes set level = 'advanced';
select lives_ok(
  $$ delete from public.participants where id = 'c5800000-0000-0000-0000-000000000002' $$,
  'a member delete on another participant is filtered, not an error'
);
select lives_ok(
  $$ delete from public.matches where id = 'e5800000-0000-0000-0000-000000000001' $$,
  'a member delete on a match is filtered, not an error'
);

-- host again, to check what the member could not change
set local request.jwt.claims = '{"sub":"a5800000-0000-0000-0000-000000000001","role":"authenticated"}';

select is(
  (select queue_position from public.matches where id = 'e5800000-0000-0000-0000-000000000001'),
  1,
  'a member cannot update a match'
);
select is(
  (select count(*)::int from public.matches where id = 'e5800000-0000-0000-0000-000000000001'),
  1,
  'a member cannot delete a match'
);
select isnt(
  (select checked_in_at from public.participants where id = 'c5800000-0000-0000-0000-000000000002'),
  null,
  'a member cannot check another participant out'
);
select is(
  (select count(*)::int from public.participants where id = 'c5800000-0000-0000-0000-000000000002'),
  1,
  'a member cannot delete another participant'
);
select is(
  (select level::text from public.guest_attributes
    where participant_id = 'c5800000-0000-0000-0000-000000000003'),
  'beginner',
  'a member cannot change a guest''s attributes'
);

select lives_ok(
  $$ update public.matches set queue_position = 5
      where id = 'e5800000-0000-0000-0000-000000000001' $$,
  'the host can still update their match'
);

select * from finish();
rollback;
