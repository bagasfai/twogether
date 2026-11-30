begin;
select plan(10);

insert into auth.users (id, email) values
  ('a5900000-0000-0000-0000-000000000001', 'at-admin@test.local'),
  ('a5900000-0000-0000-0000-000000000002', 'at-member1@test.local'),
  ('a5900000-0000-0000-0000-000000000003', 'at-member2@test.local'),
  ('a5900000-0000-0000-0000-000000000004', 'at-host@test.local');

update public.profiles set role = 'admin'
 where id = 'a5900000-0000-0000-0000-000000000001';
update public.profiles set role = 'host'
 where id = 'a5900000-0000-0000-0000-000000000004';
update public.profiles set full_name = 'Member Two'
 where id = 'a5900000-0000-0000-0000-000000000003';

insert into public.membership_plans (id, name, price_idr, quota, duration_days) values
  ('f5900000-0000-0000-0000-000000000001', 'Mutation plan', 100000, 4, 30);

insert into public.announcements (id, title, body, created_by, published_at) values
  ('f5900000-0000-0000-0000-000000000002', 'Global notice', 'Body',
   'a5900000-0000-0000-0000-000000000004', now());

set local role anon;
select is(
  (select count(*)::int from public.announcements
    where id = 'f5900000-0000-0000-0000-000000000002'),
  1,
  'a visitor can read a published community announcement'
);

set local role authenticated;

-- member
set local request.jwt.claims = '{"sub":"a5900000-0000-0000-0000-000000000002","role":"authenticated"}';

select is(
  (select count(*)::int from public.announcements
    where id = 'f5900000-0000-0000-0000-000000000002'),
  1,
  'a member can read a published community announcement'
);

update public.membership_plans set quota = 1
 where id = 'f5900000-0000-0000-0000-000000000001';
update public.profiles set full_name = 'Renamed'
 where id = 'a5900000-0000-0000-0000-000000000003';
select lives_ok(
  $$ delete from public.membership_plans where id = 'f5900000-0000-0000-0000-000000000001' $$,
  'a member delete on a plan is filtered, not an error'
);
select lives_ok(
  $$ delete from public.profiles where id = 'a5900000-0000-0000-0000-000000000003' $$,
  'a member delete on another profile is filtered, not an error'
);

-- admin
set local request.jwt.claims = '{"sub":"a5900000-0000-0000-0000-000000000001","role":"authenticated"}';

select is(
  (select quota from public.membership_plans where id = 'f5900000-0000-0000-0000-000000000001'),
  4,
  'a member cannot update a membership plan'
);
select is(
  (select full_name from public.profiles where id = 'a5900000-0000-0000-0000-000000000003'),
  'Member Two',
  'a member cannot update another member''s profile'
);
select is(
  (select count(*)::int from public.profiles where id = 'a5900000-0000-0000-0000-000000000003'),
  1,
  'a member cannot delete another member''s profile'
);

update public.membership_plans set quota = 9
 where id = 'f5900000-0000-0000-0000-000000000001';
select is(
  (select quota from public.membership_plans where id = 'f5900000-0000-0000-0000-000000000001'),
  9,
  'an admin can update a membership plan'
);

select lives_ok(
  $$ delete from public.membership_plans where id = 'f5900000-0000-0000-0000-000000000001' $$,
  'an admin can delete a membership plan'
);
select is(
  (select count(*)::int from public.membership_plans
    where id = 'f5900000-0000-0000-0000-000000000001'),
  0,
  'the admin delete actually landed'
);

select * from finish();
rollback;
