create or replace function public.series_require_host(p_series_id uuid)
returns void
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'series RPCs require read committed isolation, got %',
      current_setting('transaction_isolation') using errcode = 'JB006';
  end if;

  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = 'JB004';
  end if;

  if not exists (select 1 from public.session_series where id = p_series_id) then
    raise exception 'series not found' using errcode = 'JB008';
  end if;

  if not public.is_series_host(p_series_id) then
    raise exception 'not authorized' using errcode = 'JB007';
  end if;
end;
$$;

create or replace function public.series_require_owner(p_series_id uuid)
returns void
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'series RPCs require read committed isolation, got %',
      current_setting('transaction_isolation') using errcode = 'JB006';
  end if;

  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = 'JB004';
  end if;

  if not exists (select 1 from public.session_series where id = p_series_id) then
    raise exception 'series not found' using errcode = 'JB008';
  end if;

  if not public.is_series_owner(p_series_id) then
    raise exception 'not authorized' using errcode = 'JB007';
  end if;
end;
$$;

revoke execute on function
  public.series_require_host(uuid),
  public.series_require_owner(uuid)
from public, anon, authenticated;

create or replace function public.series_lock_not_stopped(p_series_id uuid)
returns public.session_series
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_series public.session_series;
begin
  select * into v_series
    from public.session_series
   where id = p_series_id
     for no key update;

  if v_series.status = 'stopped' then
    raise exception 'series is stopped' using errcode = 'JB033';
  end if;

  return v_series;
end;
$$;

revoke execute on function public.series_lock_not_stopped(uuid) from public, anon, authenticated;

create or replace function public.publish_series_drafts(
  p_series_id uuid,
  p_through date default null
)
returns table (published int, skipped int)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.series_require_host(p_series_id);
  perform public.series_lock_not_stopped(p_series_id);

  with changed as (
    update public.sessions s
       set status = 'scheduled',
           registration_state = 'open'
     where s.series_id = p_series_id
       and s.status = 'draft'
       and s.starts_at > now()
       and (p_through is null or s.occurrence_date <= p_through)
    returning 1
  )
  select count(*)::int into published from changed;

  select count(*)::int into skipped
    from public.sessions s
   where s.series_id = p_series_id
     and s.status = 'draft'
     and s.starts_at <= now()
     and (p_through is null or s.occurrence_date <= p_through);

  return next;
end;
$$;

create or replace function public.skip_series_date(p_series_id uuid, p_date date)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_series public.session_series;
  v_session public.sessions;
begin
  perform public.series_require_host(p_series_id);
  v_series := public.series_lock_not_stopped(p_series_id);

  if p_date is null
     or p_date < v_series.first_date
     or (p_date - v_series.first_date) % 7 <> 0
     or (v_series.ends_on is not null and p_date > v_series.ends_on) then
    raise exception 'date % is not an occurrence of this series', p_date
      using errcode = '22023';
  end if;

  select * into v_session
    from public.sessions
   where series_id = p_series_id
     and occurrence_date = p_date
     for update;

  if found then
    if v_session.status <> 'draft'
       or exists (select 1 from public.participants where session_id = v_session.id) then
      raise exception 'this week is published or has participants; cancel the session instead'
        using errcode = 'JB034';
    end if;
    delete from public.sessions where id = v_session.id;
  end if;

  insert into public.series_skips (series_id, occurrence_date, created_by)
  values (p_series_id, p_date, auth.uid())
  on conflict (series_id, occurrence_date) do nothing;
end;
$$;

create or replace function public.unskip_series_date(p_series_id uuid, p_date date)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.series_require_host(p_series_id);
  perform public.series_lock_not_stopped(p_series_id);

  delete from public.series_skips
   where series_id = p_series_id
     and occurrence_date = p_date;
end;
$$;

create or replace function public.apply_series_template(p_series_id uuid)
returns table (updated int, skipped int)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_series public.session_series;
  v_ids uuid[];
begin
  perform public.series_require_host(p_series_id);
  v_series := public.series_lock_not_stopped(p_series_id);

  perform 1
     from public.sessions s
    where s.series_id = p_series_id
      and s.status = 'draft'
    order by s.id
      for update;

  select coalesce(array_agg(s.id), '{}') into v_ids
    from public.sessions s
   where s.series_id = p_series_id
     and s.status = 'draft'
     and not exists (select 1 from public.participants p where p.session_id = s.id)
     and not exists (select 1 from public.matches m where m.session_id = s.id);

  select count(*)::int into skipped
    from public.sessions s
   where s.series_id = p_series_id
     and s.status = 'draft'
     and s.id <> all (v_ids);

  update public.sessions s
     set title = v_series.title,
         description = v_series.description,
         location = v_series.location,
         location_url = v_series.location_url,
         price = v_series.price,
         kind = v_series.kind,
         premium_surcharge_idr = v_series.premium_surcharge_idr,
         coach_count = v_series.coach_count,
         seats_per_coach = v_series.seats_per_coach,
         court_count = v_series.court_count,
         max_participants = v_series.max_participants,
         waitlist_capacity = v_series.waitlist_capacity,
         starts_at = (s.occurrence_date + v_series.start_time) at time zone 'Asia/Jakarta',
         ends_at = (s.occurrence_date + v_series.end_time) at time zone 'Asia/Jakarta'
   where s.id = any (v_ids);
  get diagnostics updated = row_count;

  delete from public.courts c
   where c.session_id = any (v_ids)
     and c.court_number > v_series.court_count;

  insert into public.courts (session_id, court_number)
  select s.id, n
    from unnest(v_ids) s (id)
   cross join generate_series(1, v_series.court_count) n
  on conflict (session_id, court_number) do nothing;

  return next;
end;
$$;

create or replace function public.set_series_status(
  p_series_id uuid,
  p_status public.series_status
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.series_require_owner(p_series_id);

  if p_status is null or p_status not in ('active', 'paused') then
    raise exception 'status must be active or paused; use stop_series to stop'
      using errcode = '22023';
  end if;

  perform public.series_lock_not_stopped(p_series_id);

  update public.session_series
     set status = p_status,
         last_error = case when p_status = 'active' then null else last_error end,
         last_error_at = case when p_status = 'active' then null else last_error_at end
   where id = p_series_id;
end;
$$;

create or replace function public.stop_series(p_series_id uuid)
returns table (deleted int, kept int)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.series_require_owner(p_series_id);
  perform public.series_lock_not_stopped(p_series_id);

  perform 1
     from public.sessions s
    where s.series_id = p_series_id
      and s.status = 'draft'
    order by s.id
      for update;

  delete from public.sessions s
   where s.series_id = p_series_id
     and s.status = 'draft'
     and not exists (select 1 from public.participants p where p.session_id = s.id)
     and not exists (select 1 from public.matches m where m.session_id = s.id);
  get diagnostics deleted = row_count;

  select count(*)::int into kept
    from public.sessions s
   where s.series_id = p_series_id
     and s.status = 'draft';

  update public.session_series
     set status = 'stopped',
         stopped_at = now()
   where id = p_series_id;

  return next;
end;
$$;

create or replace function public.add_series_cohost(p_series_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.series_require_owner(p_series_id);
  perform public.series_lock_not_stopped(p_series_id);

  if coalesce(
       (select role in ('host', 'admin') from public.profiles where id = p_user_id),
       false) = false then
    raise exception 'a series co-host must hold the host or admin role'
      using errcode = 'JB036';
  end if;

  if exists (
    select 1 from public.series_hosts
     where series_id = p_series_id and user_id = p_user_id
  ) then
    return;
  end if;

  insert into public.series_hosts (series_id, user_id, role)
  values (p_series_id, p_user_id, 'cohost');

  insert into public.session_hosts (session_id, user_id, role)
  select s.id, p_user_id, 'cohost'
    from public.sessions s
   where s.series_id = p_series_id
     and s.status in ('draft', 'scheduled')
  on conflict (session_id, user_id) do nothing;
end;
$$;

create or replace function public.remove_series_cohost(p_series_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role public.session_host_role;
begin
  perform public.series_require_owner(p_series_id);
  perform public.series_lock_not_stopped(p_series_id);

  select role into v_role
    from public.series_hosts
   where series_id = p_series_id and user_id = p_user_id;

  if not found then
    return;
  end if;

  if v_role = 'owner' then
    raise exception 'the series owner cannot be removed; transfer ownership first'
      using errcode = 'JB035';
  end if;

  delete from public.series_hosts
   where series_id = p_series_id and user_id = p_user_id;

  delete from public.session_hosts h
   using public.sessions s
   where s.id = h.session_id
     and s.series_id = p_series_id
     and s.status in ('draft', 'scheduled')
     and h.user_id = p_user_id
     and h.role = 'cohost';
end;
$$;

create or replace function public.transfer_series_ownership(p_series_id uuid, p_new_owner uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old_owner uuid;
begin
  perform public.series_require_owner(p_series_id);
  perform public.series_lock_not_stopped(p_series_id);

  select user_id into v_old_owner
    from public.series_hosts
   where series_id = p_series_id and role = 'owner';

  if p_new_owner is null or p_new_owner is not distinct from v_old_owner then
    raise exception 'the new owner must be a different co-host' using errcode = 'JB035';
  end if;

  if not exists (
    select 1 from public.series_hosts
     where series_id = p_series_id and user_id = p_new_owner and role = 'cohost'
  ) then
    raise exception 'the new owner must be a co-host of this series' using errcode = 'JB035';
  end if;

  if coalesce(
       (select role in ('host', 'admin') from public.profiles where id = p_new_owner),
       false) = false then
    raise exception 'the new owner must hold the host or admin role' using errcode = 'JB036';
  end if;

  update public.series_hosts
     set role = case when user_id = p_new_owner then 'owner'::public.session_host_role
                     else 'cohost'::public.session_host_role end
   where series_id = p_series_id
     and user_id in (p_new_owner, v_old_owner);

  update public.session_hosts h
     set role = 'cohost'
    from public.sessions s
   where s.id = h.session_id
     and s.series_id = p_series_id
     and s.status in ('draft', 'scheduled')
     and h.user_id = v_old_owner
     and h.role = 'owner';

  insert into public.session_hosts (session_id, user_id, role)
  select s.id, p_new_owner, 'owner'
    from public.sessions s
   where s.series_id = p_series_id
     and s.status in ('draft', 'scheduled')
  on conflict (session_id, user_id) do update set role = 'owner';
end;
$$;

revoke execute on function
  public.publish_series_drafts(uuid, date),
  public.skip_series_date(uuid, date),
  public.unskip_series_date(uuid, date),
  public.apply_series_template(uuid),
  public.set_series_status(uuid, public.series_status),
  public.stop_series(uuid),
  public.add_series_cohost(uuid, uuid),
  public.remove_series_cohost(uuid, uuid),
  public.transfer_series_ownership(uuid, uuid)
from public, anon;

grant execute on function
  public.publish_series_drafts(uuid, date),
  public.skip_series_date(uuid, date),
  public.unskip_series_date(uuid, date),
  public.apply_series_template(uuid),
  public.set_series_status(uuid, public.series_status),
  public.stop_series(uuid),
  public.add_series_cohost(uuid, uuid),
  public.remove_series_cohost(uuid, uuid),
  public.transfer_series_ownership(uuid, uuid)
to authenticated;
