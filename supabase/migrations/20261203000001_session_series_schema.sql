create type public.series_status as enum ('active', 'paused', 'stopped');

create table public.session_series (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  location text not null,
  location_url text,
  first_date date not null,
  weekday smallint generated always as (extract(isodow from first_date)::smallint) stored,
  start_time time not null,
  end_time time not null,
  ends_on date,
  price integer check (price >= 0),
  kind public.session_kind not null default 'open_play',
  premium_surcharge_idr int not null default 0
    constraint session_series_premium_surcharge_nonneg check (premium_surcharge_idr >= 0),
  coach_count int,
  seats_per_coach int,
  court_count int not null default 1 check (court_count > 0),
  max_participants int not null check (max_participants > 0),
  waitlist_capacity int not null default 0 check (waitlist_capacity >= 0),
  status public.series_status not null default 'active',
  created_by uuid references public.profiles (id) on delete set null,
  last_error text,
  last_error_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  stopped_at timestamptz,
  constraint session_series_time_order check (end_time > start_time),
  constraint session_series_ends_on_order check (ends_on is null or ends_on >= first_date),
  constraint session_series_drilling_shape check (
    (kind = 'open_play' and coach_count is null and seats_per_coach is null)
    or (
      kind = 'drilling'
      and coach_count is not null
      and seats_per_coach is not null
      and coach_count > 0
      and seats_per_coach > 0
      and max_participants = coach_count * seats_per_coach
      and court_count = coach_count
    )
  ),
  constraint session_series_open_play_no_surcharge check (
    kind = 'drilling' or premium_surcharge_idr = 0
  )
);

create index session_series_created_by_idx on public.session_series (created_by);

create trigger session_series_set_updated_at
before update on public.session_series
for each row execute function public.set_updated_at();

create or replace function public.series_guard_insert()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.first_date < (now() at time zone 'Asia/Jakarta')::date then
    raise exception 'first_date must be today or later' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke execute on function public.series_guard_insert() from public, anon, authenticated;

create trigger session_series_guard_insert
before insert on public.session_series
for each row execute function public.series_guard_insert();

create table public.series_hosts (
  series_id uuid not null references public.session_series (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role public.session_host_role not null default 'cohost',
  added_at timestamptz not null default now(),
  primary key (series_id, user_id)
);

create index series_hosts_user_idx on public.series_hosts (user_id);

create or replace function public.series_guard_cohost_role()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.role = 'cohost' and coalesce(
       (select role in ('host', 'admin') from public.profiles where id = new.user_id),
       false) = false then
    raise exception 'a series co-host must hold the host or admin role'
      using errcode = 'JB036';
  end if;
  return new;
end;
$$;

revoke execute on function public.series_guard_cohost_role() from public, anon, authenticated;

create trigger series_hosts_guard_cohost_role
before insert on public.series_hosts
for each row execute function public.series_guard_cohost_role();

create or replace function public.series_add_owner()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.created_by is not null then
    insert into public.series_hosts (series_id, user_id, role)
    values (new.id, new.created_by, 'owner')
    on conflict (series_id, user_id) do nothing;
  end if;
  return new;
end;
$$;

revoke execute on function public.series_add_owner() from public, anon, authenticated;

create trigger series_add_owner
after insert on public.session_series
for each row execute function public.series_add_owner();

create table public.series_skips (
  series_id uuid not null references public.session_series (id) on delete cascade,
  occurrence_date date not null,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (series_id, occurrence_date)
);

alter table public.sessions
  add column series_id uuid references public.session_series (id) on delete restrict,
  add column occurrence_date date,
  add constraint sessions_series_pair check (
    (series_id is null and occurrence_date is null)
    or (series_id is not null and occurrence_date is not null)
  );

create unique index sessions_series_occurrence_key
  on public.sessions (series_id, occurrence_date)
  where series_id is not null;

create or replace function public.sessions_series_skip_on_delete()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.series_skips (series_id, occurrence_date, created_by)
  values (old.series_id, old.occurrence_date, auth.uid())
  on conflict (series_id, occurrence_date) do nothing;
  return old;
end;
$$;

revoke execute on function public.sessions_series_skip_on_delete() from public, anon, authenticated;

create trigger sessions_series_skip_on_delete
before delete on public.sessions
for each row
when (old.series_id is not null)
execute function public.sessions_series_skip_on_delete();

create or replace function public.sessions_guard_series_columns()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.series_id is not null or new.occurrence_date is not null then
      raise exception 'series columns are set by the generator only'
        using errcode = '42501';
    end if;
  elsif new.series_id is distinct from old.series_id
     or new.occurrence_date is distinct from old.occurrence_date then
    raise exception 'series columns are set by the generator only'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

revoke execute on function public.sessions_guard_series_columns() from public, anon, authenticated;

create trigger sessions_guard_series_columns
before insert or update on public.sessions
for each row execute function public.sessions_guard_series_columns();

create or replace function public.is_series_host(p_series_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.is_admin() or exists (
    select 1 from public.series_hosts
     where series_id = p_series_id
       and user_id = auth.uid()
  );
$$;

create or replace function public.is_series_owner(p_series_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.is_admin() or exists (
    select 1 from public.series_hosts
     where series_id = p_series_id
       and user_id = auth.uid()
       and role = 'owner'
  );
$$;

revoke execute on function
  public.is_series_host(uuid),
  public.is_series_owner(uuid)
from public, anon;

grant execute on function
  public.is_series_host(uuid),
  public.is_series_owner(uuid)
to authenticated;

alter table public.session_series enable row level security;
alter table public.series_hosts enable row level security;
alter table public.series_skips enable row level security;

revoke all on public.session_series, public.series_hosts, public.series_skips
  from anon, authenticated;

grant select on public.session_series, public.series_hosts, public.series_skips
  to authenticated;

grant insert (
  id, title, description, location, location_url, first_date, start_time, end_time,
  ends_on, price, kind, premium_surcharge_idr, coach_count, seats_per_coach,
  court_count, max_participants, waitlist_capacity, created_by
) on public.session_series to authenticated;

grant update (
  title, description, start_time, end_time, location, location_url, price,
  premium_surcharge_idr, coach_count, seats_per_coach, court_count,
  max_participants, waitlist_capacity, ends_on
) on public.session_series to authenticated;

create policy session_series_select_host on public.session_series
  for select to authenticated
  using (public.is_series_host(id));

create policy session_series_insert_host on public.session_series
  for insert to authenticated
  with check (
    public.current_user_role() in ('host', 'admin')
    and created_by = auth.uid()
  );

create policy session_series_update_owner on public.session_series
  for update to authenticated
  using (public.is_series_owner(id))
  with check (public.is_series_owner(id));

create policy series_hosts_select_host on public.series_hosts
  for select to authenticated
  using (public.is_series_host(series_id));

create policy series_skips_select_host on public.series_skips
  for select to authenticated
  using (public.is_series_host(series_id));
