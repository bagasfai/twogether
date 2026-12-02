-- Account deletion: reports keep their totals.
--
-- delete_account detaches participants, memberships and session_hosts
-- (user_id = null, anonymized_at set). The per-member reports used to join
-- profiles, so those rows dropped out and totals changed. Each report now adds
-- one aggregate row for anonymized rows, ordered last, with a null id:
-- 'Former members' (report_attendance, report_members) and 'Former hosts'
-- (report_hosts). report_revenue left-joins profiles and labels an anonymized
-- membership 'Former member'. Guests (user_id null, anonymized_at null) stay
-- out of the per-member reports as before.
--
-- report_members' membership columns stay a snapshot of active memberships
-- (cancelled_at is null). delete_account forfeits memberships, so a deleted
-- member's membership leaves that snapshot; only attended_count is history.
--
-- Signatures, return columns and the is_admin() checks are unchanged from
-- 20261104000001-4.

create or replace function public.report_attendance(
  p_from date default null,
  p_to date default null
)
returns table (
  member_id uuid,
  full_name text,
  registered_count int,
  attended_count int,
  no_show_count int,
  cancelled_count int,
  attendance_rate numeric,
  last_attended_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_to date;
  v_from date;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  v_to := coalesce(p_to, (pg_catalog.now() at time zone 'Asia/Jakarta')::date);
  v_from := coalesce(p_from, v_to - 29);

  return query
    select
      pa.user_id,
      case when pa.user_id is null then 'Former members'
           else coalesce(nullif(pg_catalog.btrim(pr.full_name), ''), 'Unnamed member') end,
      (pg_catalog.count(*) filter (where pa.status = 'confirmed'))::int,
      (pg_catalog.count(*) filter (
        where pa.status = 'confirmed' and pa.checked_in_at is not null))::int,
      (pg_catalog.count(*) filter (
        where pa.status = 'confirmed' and pa.no_show_at is not null))::int,
      (pg_catalog.count(*) filter (where pa.status = 'cancelled'))::int,
      pg_catalog.round(
        100.0
          * (pg_catalog.count(*) filter (
              where pa.status = 'confirmed' and pa.checked_in_at is not null))
          / nullif(pg_catalog.count(*) filter (where pa.status = 'confirmed'), 0),
        1),
      pg_catalog.max(pa.checked_in_at) filter (where pa.status = 'confirmed')
    from public.participants pa
    left join public.profiles pr on pr.id = pa.user_id
    join public.sessions s on s.id = pa.session_id
    where (pa.user_id is not null or pa.anonymized_at is not null)
      and s.status not in ('cancelled', 'draft')
      and (s.starts_at at time zone 'Asia/Jakarta')::date between v_from and v_to
      and pa.status in ('confirmed', 'cancelled')
    group by pa.user_id, pr.full_name
    order by (pa.user_id is null), 4 desc, 2
    limit 5001;
end;
$$;

create or replace function public.report_revenue(
  p_from date default null,
  p_to date default null
)
returns table (
  row_kind text,
  ref_id uuid,
  label text,
  occurred_at timestamptz,
  price int,
  confirmed_count int,
  covered_count int,
  paid_count int,
  unpaid_count int,
  cash_collected bigint,
  outstanding bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_to date;
  v_from date;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  v_to := coalesce(p_to, (pg_catalog.now() at time zone 'Asia/Jakarta')::date);
  v_from := coalesce(p_from, v_to - 29);

  return query
    select *
    from (
      select
        'session'::text as row_kind,
        s.id as ref_id,
        s.title as label,
        s.starts_at as occurred_at,
        s.price as price,
        pg_catalog.count(pa.id)::int as confirmed_count,
        (pg_catalog.count(pa.id) filter (where pa.covered))::int as covered_count,
        (pg_catalog.count(pa.id) filter (
          where not pa.covered and pa.paid_at is not null))::int as paid_count,
        (pg_catalog.count(pa.id) filter (
          where not pa.covered and pa.paid_at is null))::int as unpaid_count,
        ((pg_catalog.count(pa.id) filter (
          where not pa.covered and pa.paid_at is not null))
          * coalesce(s.price, 0))::bigint as cash_collected,
        ((pg_catalog.count(pa.id) filter (
          where not pa.covered and pa.paid_at is null))
          * coalesce(s.price, 0))::bigint as outstanding
      from public.sessions s
      left join lateral (
        select
          p.id,
          p.paid_at,
          exists (
            select 1
            from public.membership_usages mu
            where mu.participant_id = p.id
              and mu.refunded_at is null
          ) as covered
        from public.participants p
        where p.session_id = s.id
          and p.status = 'confirmed'
      ) pa on true
      where s.status not in ('cancelled', 'draft')
        and (s.starts_at at time zone 'Asia/Jakarta')::date between v_from and v_to
      group by s.id, s.title, s.starts_at, s.price

      union all

      select
        'membership'::text,
        m.id,
        case when m.anonymized_at is not null then 'Former member'
             else coalesce(nullif(pg_catalog.btrim(pr.full_name), ''), 'Unnamed member') end,
        m.payment_received_at,
        m.price_idr,
        0,
        0,
        1,
        0,
        m.price_idr::bigint,
        0::bigint
      from public.memberships m
      left join public.profiles pr on pr.id = m.user_id
      where m.payment_received_at is not null
        and (m.payment_received_at at time zone 'Asia/Jakarta')::date
              between v_from and v_to
    ) r
    order by r.row_kind desc, r.occurred_at desc
    limit 5001;
end;
$$;

create or replace function public.report_members(
  p_from date default null,
  p_to date default null
)
returns table (
  member_id uuid,
  full_name text,
  plan_price_idr int,
  quota_total int,
  quota_used int,
  quota_left int,
  started_at timestamptz,
  expires_at timestamptz,
  has_active_membership boolean,
  attended_count int
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_to date;
  v_from date;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  v_to := coalesce(p_to, (pg_catalog.now() at time zone 'Asia/Jakarta')::date);
  v_from := coalesce(p_from, v_to - 29);

  return query
    select
      r.member_id,
      r.full_name,
      r.plan_price_idr,
      r.quota_total,
      r.quota_used,
      r.quota_left,
      r.started_at,
      r.expires_at,
      r.has_active_membership,
      r.attended_count
    from (
      select
        pr.id as member_id,
        coalesce(nullif(pg_catalog.btrim(pr.full_name), ''), 'Unnamed member') as full_name,
        am.price_idr as plan_price_idr,
        am.quota_total as quota_total,
        case when am.id is null then null
             else coalesce(u.used, 0)::int end as quota_used,
        case when am.id is null then null
             else (am.quota_total - coalesce(u.used, 0))::int end as quota_left,
        am.started_at as started_at,
        am.expires_at as expires_at,
        (am.id is not null) as has_active_membership,
        coalesce(att.attended, 0)::int as attended_count
      from public.profiles pr
      left join lateral (
        select m.id, m.price_idr, m.quota_total, m.started_at, m.expires_at
        from public.memberships m
        where m.user_id = pr.id
          and m.started_at is not null
          and m.cancelled_at is null
          and m.expires_at > pg_catalog.now()
        order by m.started_at desc, m.id
        limit 1
      ) am on true
      left join lateral (
        select pg_catalog.count(*) as used
        from public.membership_usages mu
        where mu.membership_id = am.id
          and mu.refunded_at is null
      ) u on am.id is not null
      left join lateral (
        select pg_catalog.count(*) as attended
        from public.participants p
        join public.sessions s on s.id = p.session_id
        where p.user_id = pr.id
          and p.status = 'confirmed'
          and p.checked_in_at is not null
          and s.status not in ('cancelled', 'draft')
          and (s.starts_at at time zone 'Asia/Jakarta')::date between v_from and v_to
      ) att on true

      union all

      select
        null::uuid,
        'Former members',
        fm.price_idr::int,
        fm.quota_total::int,
        fm.quota_used::int,
        (fm.quota_total - fm.quota_used)::int,
        fm.started_at,
        fm.expires_at,
        fm.memberships > 0,
        fa.attended::int
      from (
        select
          pg_catalog.count(*) as memberships,
          pg_catalog.sum(m.price_idr) as price_idr,
          pg_catalog.sum(m.quota_total) as quota_total,
          pg_catalog.sum((
            select pg_catalog.count(*)
            from public.membership_usages mu
            where mu.membership_id = m.id
              and mu.refunded_at is null
          )) as quota_used,
          pg_catalog.max(m.started_at) as started_at,
          pg_catalog.max(m.expires_at) as expires_at
        from public.memberships m
        where m.user_id is null
          and m.anonymized_at is not null
          and m.started_at is not null
          and m.cancelled_at is null
          and m.expires_at > pg_catalog.now()
      ) fm
      cross join (
        select
          pg_catalog.count(*) as participations,
          pg_catalog.count(*) filter (
            where p.status = 'confirmed' and p.checked_in_at is not null) as attended
        from public.participants p
        join public.sessions s on s.id = p.session_id
        where p.user_id is null
          and p.anonymized_at is not null
          and s.status not in ('cancelled', 'draft')
          and (s.starts_at at time zone 'Asia/Jakarta')::date between v_from and v_to
      ) fa
      where fm.memberships > 0 or fa.participations > 0
    ) r
    order by (r.member_id is null), r.attended_count desc, r.full_name
    limit 5001;
end;
$$;

create or replace function public.report_hosts(
  p_from date default null,
  p_to date default null
)
returns table (
  host_id uuid,
  full_name text,
  sessions_hosted int,
  completed_sessions int,
  cancelled_sessions int,
  avg_fill_rate numeric,
  peak_waitlist int,
  participant_cancellations int
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_to date;
  v_from date;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  v_to := coalesce(p_to, (pg_catalog.now() at time zone 'Asia/Jakarta')::date);
  v_from := coalesce(p_from, v_to - 29);

  return query
    select
      r.host_id,
      r.full_name,
      r.sessions_hosted,
      r.completed_sessions,
      r.cancelled_sessions,
      r.avg_fill_rate,
      r.peak_waitlist,
      r.participant_cancellations
    from (
      select
        sh.user_id as host_id,
        case when sh.user_id is null then 'Former hosts'
             else coalesce(nullif(pg_catalog.btrim(pr.full_name), ''), 'Unnamed member')
        end as full_name,
        pg_catalog.count(*)::int as sessions_hosted,
        (pg_catalog.count(*) filter (where s.status = 'completed'))::int as completed_sessions,
        (pg_catalog.count(*) filter (where s.status = 'cancelled'))::int as cancelled_sessions,
        pg_catalog.round(
          pg_catalog.avg(pc.confirmed * 100.0 / nullif(s.max_participants, 0))
            filter (where s.status <> 'cancelled'),
          1
        ) as avg_fill_rate,
        coalesce(
          pg_catalog.max(pc.waiting) filter (where s.status <> 'cancelled'),
          0
        )::int as peak_waitlist,
        coalesce(pg_catalog.sum(pc.cancelled), 0)::int as participant_cancellations
      from public.session_hosts sh
      join public.sessions s on s.id = sh.session_id
      left join public.profiles pr on pr.id = sh.user_id
      left join lateral (
        select
          pg_catalog.count(*) filter (where p.status = 'confirmed') as confirmed,
          pg_catalog.count(*) filter (where p.status = 'waiting_list') as waiting,
          pg_catalog.count(*) filter (where p.status = 'cancelled') as cancelled
        from public.participants p
        where p.session_id = s.id
      ) pc on true
      where (sh.user_id is not null or sh.anonymized_at is not null)
        and s.status <> 'draft'
        and (s.starts_at at time zone 'Asia/Jakarta')::date between v_from and v_to
      group by sh.user_id, pr.full_name
    ) r
    order by (r.host_id is null), r.sessions_hosted desc, r.full_name
    limit 5001;
end;
$$;
