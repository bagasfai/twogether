create or replace function public.series_generate_core(p_series_id uuid)
returns int
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_series public.session_series;
  v_owner uuid;
  v_today date := (now() at time zone 'Asia/Jakarta')::date;
  v_ids uuid[];
begin
  select * into v_series
    from public.session_series
   where id = p_series_id
     for no key update;

  if not found or v_series.status <> 'active' then
    return 0;
  end if;

  select h.user_id into v_owner
    from public.series_hosts h
    join public.profiles p on p.id = h.user_id
   where h.series_id = p_series_id
     and h.role = 'owner'
     and p.role in ('host', 'admin');

  if v_owner is null then
    update public.session_series
       set status = 'paused',
           last_error = 'series owner is missing or no longer holds the host or admin role',
           last_error_at = now()
     where id = p_series_id;
    return 0;
  end if;

  if v_series.last_error is not null or v_series.last_error_at is not null then
    update public.session_series
       set last_error = null,
           last_error_at = null
     where id = p_series_id;
  end if;

  with inserted as (
    insert into public.sessions (
      title, description, starts_at, ends_at, location, location_url,
      court_count, max_participants, waitlist_capacity, registration_state, status,
      created_by, price, kind, premium_surcharge_idr, coach_count, seats_per_coach,
      series_id, occurrence_date
    )
    select v_series.title, v_series.description,
           (d + v_series.start_time) at time zone 'Asia/Jakarta',
           (d + v_series.end_time) at time zone 'Asia/Jakarta',
           v_series.location, v_series.location_url,
           v_series.court_count, v_series.max_participants, v_series.waitlist_capacity,
           'closed', 'draft',
           v_owner, v_series.price, v_series.kind, v_series.premium_surcharge_idr,
           v_series.coach_count, v_series.seats_per_coach,
           p_series_id, d
      from (
        select g::date as d
          from generate_series(v_series.first_date, v_today + 56, interval '7 days') g
      ) dates
     where d >= v_today
       and (v_series.ends_on is null or d <= v_series.ends_on)
       and not exists (
         select 1 from public.series_skips k
          where k.series_id = p_series_id
            and k.occurrence_date = dates.d
       )
    on conflict (series_id, occurrence_date) where series_id is not null do nothing
    returning id
  )
  select coalesce(array_agg(id), '{}') into v_ids from inserted;

  if cardinality(v_ids) = 0 then
    return 0;
  end if;

  insert into public.session_hosts (session_id, user_id, role)
  select s.id, h.user_id, 'cohost'
    from unnest(v_ids) s (id)
   cross join public.series_hosts h
    join public.profiles p on p.id = h.user_id
   where h.series_id = p_series_id
     and h.role = 'cohost'
     and p.role in ('host', 'admin')
  on conflict (session_id, user_id) do nothing;

  insert into public.courts (session_id, court_number)
  select s.id, n
    from unnest(v_ids) s (id)
   cross join generate_series(1, v_series.court_count) n;

  return cardinality(v_ids);
end;
$$;

revoke execute on function public.series_generate_core(uuid) from public, anon, authenticated;

create or replace function public.generate_series_now(p_series_id uuid)
returns int
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_status public.series_status;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'generate_series_now requires read committed isolation, got %',
      current_setting('transaction_isolation') using errcode = 'JB006';
  end if;

  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = 'JB004';
  end if;

  select status into v_status from public.session_series where id = p_series_id;
  if not found then
    raise exception 'series not found' using errcode = 'JB008';
  end if;

  if not public.is_series_host(p_series_id) then
    raise exception 'not authorized' using errcode = 'JB007';
  end if;

  if v_status <> 'active' then
    raise exception 'series is not active' using errcode = 'JB033';
  end if;

  return public.series_generate_core(p_series_id);
end;
$$;

revoke execute on function public.generate_series_now(uuid) from public, anon;
grant execute on function public.generate_series_now(uuid) to authenticated;

create or replace function public.generate_all_series()
returns table (series int, created int, failed int)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
  v_created int;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'generate_all_series requires read committed isolation, got %',
      current_setting('transaction_isolation') using errcode = 'JB006';
  end if;

  series := 0;
  created := 0;
  failed := 0;

  for v_id in
    select s.id from public.session_series s where s.status = 'active' order by s.id
  loop
    series := series + 1;
    begin
      v_created := public.series_generate_core(v_id);
      created := created + v_created;
      if v_created = 0 and exists (
        select 1 from public.session_series s where s.id = v_id and s.status = 'paused'
      ) then
        failed := failed + 1;
      end if;
    exception when others then
      failed := failed + 1;
      update public.session_series s
         set last_error = sqlerrm,
             last_error_at = now()
       where s.id = v_id;
    end;
  end loop;

  return next;
end;
$$;

revoke execute on function public.generate_all_series() from public, anon, authenticated;
grant execute on function public.generate_all_series() to service_role;
