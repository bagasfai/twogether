begin;
select plan(14);

insert into auth.users (id, email) values
  ('a5700000-0000-0000-0000-000000000001', 'sh-owner@test.local'),
  ('a5700000-0000-0000-0000-000000000002', 'sh-cohost@test.local'),
  ('a5700000-0000-0000-0000-000000000003', 'sh-newhost@test.local'),
  ('a5700000-0000-0000-0000-000000000004', 'sh-member@test.local');

update public.profiles set role = 'host'
 where id in ('a5700000-0000-0000-0000-000000000001',
              'a5700000-0000-0000-0000-000000000002',
              'a5700000-0000-0000-0000-000000000003');

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, created_by,
   status, registration_state)
values
  ('b5700000-0000-0000-0000-000000000001', 'Hosting session',
   now() + interval '1 day', now() + interval '1 day 2 hours', 'GOR A', 8,
   'a5700000-0000-0000-0000-000000000001', 'scheduled', 'open');

insert into public.session_hosts (session_id, user_id, role) values
  ('b5700000-0000-0000-0000-000000000001',
   'a5700000-0000-0000-0000-000000000002', 'cohost');

set local role authenticated;

-- owner
set local request.jwt.claims = '{"sub":"a5700000-0000-0000-0000-000000000001","role":"authenticated"}';

select lives_ok(
  $$ insert into public.sessions
       (id, title, starts_at, ends_at, location, max_participants, created_by)
     values
       ('b5700000-0000-0000-0000-000000000002', 'Host-created draft',
        now() + interval '3 days', now() + interval '3 days 2 hours', 'GOR B', 8,
        'a5700000-0000-0000-0000-000000000001') $$,
  'a host can insert a session they create'
);
select is(
  (select count(*)::int from public.sessions
    where id = 'b5700000-0000-0000-0000-000000000002'),
  1,
  'the host-created session landed'
);

select lives_ok(
  $$ insert into public.session_hosts (session_id, user_id, role)
     values ('b5700000-0000-0000-0000-000000000001',
             'a5700000-0000-0000-0000-000000000003', 'cohost') $$,
  'the owner can add a co-host'
);
select is(
  (select count(*)::int from public.session_hosts
    where session_id = 'b5700000-0000-0000-0000-000000000001'),
  3,
  'the co-host row landed'
);

select lives_ok(
  $$ update public.session_hosts set added_at = '2000-01-01'
      where session_id = 'b5700000-0000-0000-0000-000000000001'
        and user_id = 'a5700000-0000-0000-0000-000000000003' $$,
  'the owner can update a host row'
);
select is(
  (select added_at from public.session_hosts
    where session_id = 'b5700000-0000-0000-0000-000000000001'
      and user_id = 'a5700000-0000-0000-0000-000000000003'),
  '2000-01-01'::timestamptz,
  'the owner update actually landed'
);

-- co-host (not owner)
set local request.jwt.claims = '{"sub":"a5700000-0000-0000-0000-000000000002","role":"authenticated"}';

delete from public.session_hosts
 where session_id = 'b5700000-0000-0000-0000-000000000001'
   and user_id = 'a5700000-0000-0000-0000-000000000003';
select is(
  (select count(*)::int from public.session_hosts
    where session_id = 'b5700000-0000-0000-0000-000000000001'),
  3,
  'a co-host cannot remove another host'
);

-- member
set local request.jwt.claims = '{"sub":"a5700000-0000-0000-0000-000000000004","role":"authenticated"}';

select is(
  (select count(*)::int from public.session_hosts
    where session_id = 'b5700000-0000-0000-0000-000000000001'),
  3,
  'any signed-in member can read a session''s host list'
);

update public.sessions set title = 'Hijacked'
 where id = 'b5700000-0000-0000-0000-000000000001';
select lives_ok(
  $$ delete from public.sessions where id = 'b5700000-0000-0000-0000-000000000001' $$,
  'a member delete on a session is filtered, not an error'
);

-- owner again, to check what the member could not change
set local request.jwt.claims = '{"sub":"a5700000-0000-0000-0000-000000000001","role":"authenticated"}';

select is(
  (select title from public.sessions where id = 'b5700000-0000-0000-0000-000000000001'),
  'Hosting session',
  'a member cannot update a session they do not host'
);
select is(
  (select count(*)::int from public.sessions where id = 'b5700000-0000-0000-0000-000000000001'),
  1,
  'a member cannot delete a session they do not host'
);

delete from public.session_hosts
 where session_id = 'b5700000-0000-0000-0000-000000000001'
   and user_id = 'a5700000-0000-0000-0000-000000000003';
select is(
  (select count(*)::int from public.session_hosts
    where session_id = 'b5700000-0000-0000-0000-000000000001'),
  2,
  'the owner can remove a co-host'
);

select lives_ok(
  $$ delete from public.sessions where id = 'b5700000-0000-0000-0000-000000000002' $$,
  'a host can delete a session they host'
);
select is(
  (select count(*)::int from public.sessions where id = 'b5700000-0000-0000-0000-000000000002'),
  0,
  'the host delete actually landed'
);

select * from finish();
rollback;
