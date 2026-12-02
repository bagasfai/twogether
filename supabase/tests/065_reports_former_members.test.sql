-- Covers migration 20261202000003_reports_former_members.sql.
--
-- Reports run as the superuser with an admin JWT (they are security definer
-- and check is_admin()). Range is past-only: Jakarta today - 20 to today - 1.

begin;
select plan(17);

-- 01 admin A; 02 member M1 (deleted); 03 member M2 (kept); 04 host H (deleted).
insert into auth.users (id, email)
select ('000000' || lpad(n::text, 2, '0') || '-0065-0065-0065-000000000000')::uuid,
       'u' || n || '-065@test.local'
  from generate_series(1, 4) n;

update public.profiles set full_name = 'Member ' || right(id::text, 2)
 where id::text like '%-0065-%';
update public.profiles set role = 'admin'
 where id = '00000001-0065-0065-0065-000000000000';
update public.profiles set role = 'host'
 where id = '00000004-0065-0065-0065-000000000000';

insert into public.sessions
  (id, title, starts_at, ends_at, location, max_participants, waitlist_capacity,
   court_count, created_by, status, registration_state, price)
select s.id::uuid, 'S', s.starts, s.starts + interval '2 hours', 'GOR', 4, 5, 1,
       '00000004-0065-0065-0065-000000000000', s.status::public.session_status, 'closed', 50000
  from (values
    ('a6500001-0065-0000-0000-000000000000', now() - interval '10 days', 'completed'),
    ('a6500002-0065-0000-0000-000000000000', now() - interval '5 days', 'completed'),
    ('a6500003-0065-0000-0000-000000000000', now() - interval '7 days', 'cancelled')
  ) as s(id, starts, status);

insert into public.participants
  (id, session_id, user_id, status, registered_at, checked_in_at, no_show_at, paid_at, cancelled_at)
values
  ('b6500101-0065-0000-0000-000000000000', 'a6500001-0065-0000-0000-000000000000',
   '00000002-0065-0065-0065-000000000000', 'confirmed', now() - interval '11 days',
   now() - interval '10 days', null, now() - interval '10 days', null),
  ('b6500102-0065-0000-0000-000000000000', 'a6500001-0065-0000-0000-000000000000',
   '00000003-0065-0065-0065-000000000000', 'confirmed', now() - interval '11 days',
   now() - interval '10 days', null, null, null),
  ('b6500201-0065-0000-0000-000000000000', 'a6500002-0065-0000-0000-000000000000',
   '00000002-0065-0065-0065-000000000000', 'confirmed', now() - interval '6 days',
   null, now() - interval '5 days', null, null),
  ('b6500202-0065-0000-0000-000000000000', 'a6500002-0065-0000-0000-000000000000',
   '00000003-0065-0065-0065-000000000000', 'cancelled', now() - interval '6 days',
   null, null, null, now() - interval '6 days');
insert into public.participants
  (id, session_id, user_id, guest_name, registered_by, status, registered_at, paid_at)
values
  ('b6500203-0065-0000-0000-000000000000', 'a6500002-0065-0000-0000-000000000000',
   null, 'Guest', '00000002-0065-0065-0065-000000000000', 'confirmed',
   now() - interval '6 days', now() - interval '5 days');

insert into public.memberships
  (id, user_id, price_idr, quota_total, duration_days, refund_cutoff_hours,
   started_at, expires_at, payment_received_at)
values
  ('e6500002-0065-0000-0000-000000000000', '00000002-0065-0065-0065-000000000000',
   300000, 5, 30, 24, now() - interval '3 days', now() + interval '27 days', now() - interval '3 days'),
  ('e6500003-0065-0000-0000-000000000000', '00000003-0065-0065-0065-000000000000',
   200000, 4, 30, 24, now() - interval '4 days', now() + interval '26 days', now() - interval '4 days');

create function pg_temp.rf() returns date language sql
as $$ select (now() at time zone 'Asia/Jakarta')::date - 20 $$;
create function pg_temp.rt() returns date language sql
as $$ select (now() at time zone 'Asia/Jakarta')::date - 1 $$;

create temp table snap (phase text, report text, col text, total numeric);

create function pg_temp.take(p_phase text) returns void
language sql
as $$
  insert into snap
  select p_phase, 'attendance', c.col, c.total
    from (select sum(registered_count) a, sum(attended_count) b, sum(no_show_count) c,
                 sum(cancelled_count) d, sum(attendance_rate) e,
                 extract(epoch from max(last_attended_at)) f
            from public.report_attendance(pg_temp.rf(), pg_temp.rt())) r,
         lateral (values ('registered_count', r.a), ('attended_count', r.b),
                         ('no_show_count', r.c), ('cancelled_count', r.d),
                         ('attendance_rate', r.e), ('last_attended_at', r.f)) c(col, total);
  insert into snap
  select p_phase, 'hosts', c.col, c.total
    from (select sum(sessions_hosted) a, sum(completed_sessions) b, sum(cancelled_sessions) c,
                 sum(avg_fill_rate) d, sum(peak_waitlist) e, sum(participant_cancellations) f
            from public.report_hosts(pg_temp.rf(), pg_temp.rt())) r,
         lateral (values ('sessions_hosted', r.a), ('completed_sessions', r.b),
                         ('cancelled_sessions', r.c), ('avg_fill_rate', r.d),
                         ('peak_waitlist', r.e), ('participant_cancellations', r.f)) c(col, total);
  insert into snap
  select p_phase, 'revenue', c.col, c.total
    from (select sum(price) a, sum(confirmed_count) b, sum(covered_count) c, sum(paid_count) d,
                 sum(unpaid_count) e, sum(cash_collected) f, sum(outstanding) g, count(*) h
            from public.report_revenue(pg_temp.rf(), pg_temp.rt())) r,
         lateral (values ('price', r.a), ('confirmed_count', r.b), ('covered_count', r.c),
                         ('paid_count', r.d), ('unpaid_count', r.e), ('cash_collected', r.f),
                         ('outstanding', r.g), ('rows', r.h)) c(col, total);
  insert into snap
  select p_phase, 'members', c.col, c.total
    from (select sum(attended_count) a, sum(plan_price_idr) b, sum(quota_total) c,
                 count(*) filter (where has_active_membership) d
            from public.report_members(pg_temp.rf(), pg_temp.rt())) r,
         lateral (values ('attended_count', r.a), ('plan_price_idr', r.b),
                         ('quota_total', r.c), ('active_count', r.d)) c(col, total);
$$;

set local request.jwt.claims = '{"sub":"00000001-0065-0065-0065-000000000000","role":"authenticated"}';
select pg_temp.take('before');

select ok(
  (select total from snap where phase = 'before' and report = 'attendance' and col = 'registered_count') >= 3
  and (select total from snap where phase = 'before' and report = 'hosts' and col = 'sessions_hosted') >= 3,
  'fixture is in range of the reports'
);

set local request.jwt.claims = '{"sub":"00000002-0065-0065-0065-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.delete_account('00000002-0065-0065-0065-000000000000') $$,
  'member deletes their own account'
);
set local request.jwt.claims = '{"sub":"00000001-0065-0065-0065-000000000000","role":"authenticated"}';
select lives_ok(
  $$ select public.delete_account('00000004-0065-0065-0065-000000000000') $$,
  'admin deletes the host'
);
delete from auth.users
 where id in ('00000002-0065-0065-0065-000000000000', '00000004-0065-0065-0065-000000000000');

select pg_temp.take('after');

select results_eq(
  $$ select col, total from snap where phase = 'after' and report = 'attendance' order by col $$,
  $$ select col, total from snap where phase = 'before' and report = 'attendance' order by col $$,
  'report_attendance totals are unchanged'
);
select results_eq(
  $$ select col, total from snap where phase = 'after' and report = 'hosts' order by col $$,
  $$ select col, total from snap where phase = 'before' and report = 'hosts' order by col $$,
  'report_hosts totals are unchanged'
);
select results_eq(
  $$ select col, total from snap where phase = 'after' and report = 'revenue' order by col $$,
  $$ select col, total from snap where phase = 'before' and report = 'revenue' order by col $$,
  'report_revenue totals are unchanged'
);
select results_eq(
  $$ select total from snap where phase = 'after' and report = 'members' and col = 'attended_count' $$,
  $$ select total from snap where phase = 'before' and report = 'members' and col = 'attended_count' $$,
  'report_members attended_count total is unchanged'
);

select is(
  (select a.total - b.total from snap a join snap b using (report, col)
    where a.phase = 'after' and b.phase = 'before' and report = 'members' and col = 'plan_price_idr'),
  -300000::numeric,
  'forfeited membership leaves the plan price snapshot'
);
select is(
  (select a.total - b.total from snap a join snap b using (report, col)
    where a.phase = 'after' and b.phase = 'before' and report = 'members' and col = 'quota_total'),
  -5::numeric,
  'forfeited membership leaves the quota snapshot'
);
select is(
  (select a.total - b.total from snap a join snap b using (report, col)
    where a.phase = 'after' and b.phase = 'before' and report = 'members' and col = 'active_count'),
  -1::numeric,
  'forfeited membership no longer counts as active'
);

select ok(
  exists (select 1 from public.report_attendance(pg_temp.rf(), pg_temp.rt())
           where member_id is null and full_name = 'Former members'),
  'report_attendance has a Former members row'
);
select ok(
  exists (select 1 from public.report_members(pg_temp.rf(), pg_temp.rt())
           where member_id is null and full_name = 'Former members'),
  'report_members has a Former members row'
);
select ok(
  exists (select 1 from public.report_hosts(pg_temp.rf(), pg_temp.rt())
           where host_id is null and full_name = 'Former hosts'),
  'report_hosts has a Former hosts row'
);
select is(
  (select label from public.report_revenue(pg_temp.rf(), pg_temp.rt())
    where ref_id = 'e6500002-0065-0000-0000-000000000000'),
  'Former member',
  'report_revenue labels an anonymized membership Former member'
);

select is(
  (select full_name from public.report_attendance(pg_temp.rf(), pg_temp.rt()) with ordinality r
    order by r.ordinality desc limit 1),
  'Former members',
  'Former members is the last report_attendance row'
);
select is(
  (select full_name from public.report_members(pg_temp.rf(), pg_temp.rt()) with ordinality r
    order by r.ordinality desc limit 1),
  'Former members',
  'Former members is the last report_members row'
);
select is(
  (select full_name from public.report_hosts(pg_temp.rf(), pg_temp.rt()) with ordinality r
    order by r.ordinality desc limit 1),
  'Former hosts',
  'Former hosts is the last report_hosts row'
);

select * from finish();
rollback;
