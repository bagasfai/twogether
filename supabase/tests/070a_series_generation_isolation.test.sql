begin;
set transaction isolation level repeatable read;

select plan(2);

insert into auth.users (id, email) values
  ('00000001-070a-070a-070a-000000000000', 'user-070a@test.local');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000001-070a-070a-070a-000000000000","role":"authenticated"}';

select throws_ok(
  $$ select public.generate_series_now(gen_random_uuid()) $$,
  'JB006', null,
  'generate_series_now refuses to run under repeatable read');

reset role;
set local role service_role;

select throws_ok(
  $$ select * from public.generate_all_series() $$,
  'JB006', null,
  'generate_all_series refuses to run under repeatable read');

select * from finish();
rollback;
