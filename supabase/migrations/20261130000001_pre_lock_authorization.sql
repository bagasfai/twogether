-- Authorization before the session advisory lock, for transfer_participation
-- and adjust_session_capacity. Both took pg_advisory_xact_lock first and
-- checked the caller after, so any signed-in user could queue on a session's
-- lock and stall the hosts and members working on it. The check now runs
-- before the lock, so an unauthorized caller fails fast and never queues.
-- There is no second check after the lock, as in host_add_participant.
--
-- transfer_participation: the seat's session_id and user_id are read without
-- a lock. That is enough for the check because user_id on a participant row
-- never changes: a transfer inserts or revives the target's own row and only
-- cancels the old one. After the lock the seat is still read FOR UPDATE for
-- the status checks, and v_is_host still drives the starts_at rule.
--
-- adjust_session_capacity: is_session_host now runs before the lock. A
-- non-admin on a missing session gets JB007 instead of JB008, so the error no
-- longer tells an outsider whether a session exists; an admin still gets
-- JB008 after the lock. The lock order was already advisory-then-row (the
-- same as start_session) and is unchanged.
--
-- Bodies are otherwise those of 20261028000004 and 20261028000005; the
-- signatures, grants and errors are unchanged.

create or replace function public.transfer_participation(
  p_participant_id uuid,
  p_to_user_id uuid
)
returns public.participants
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_session_id uuid;
  v_owner uuid;
  v_old public.participants;
  v_session public.sessions;
  v_is_host boolean;
  v_target_status public.participant_status;
  v_target_id uuid;
  v_new public.participants;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'transfer_participation requires read committed isolation, got %',
      current_setting('transaction_isolation') using errcode = 'JB006';
  end if;

  if v_user is null then
    raise exception 'not authenticated' using errcode = 'JB004';
  end if;

  select session_id, user_id into v_session_id, v_owner
    from public.participants where id = p_participant_id;
  if v_session_id is null then
    raise exception 'participant not found' using errcode = 'JB008';
  end if;

  v_is_host := public.is_session_host(v_session_id);
  -- A guest seat has user_id null: a bare comparison is NULL and would let
  -- any caller through, so coalesce it to false.
  if not (v_is_host or coalesce(v_owner = v_user, false)) then
    raise exception 'not authorized' using errcode = 'JB007';
  end if;

  perform pg_advisory_xact_lock(public.session_lock_key(v_session_id));

  select * into v_old from public.participants
   where id = p_participant_id for update;
  select * into v_session from public.sessions
   where id = v_session_id;

  if v_old.status is distinct from 'confirmed' then
    raise exception 'only a confirmed seat can be handed over' using errcode = 'JB022';
  end if;

  if v_session.status not in ('scheduled', 'live') then
    raise exception 'session is not open for seat changes' using errcode = 'JB023';
  end if;
  if not v_is_host and now() >= v_session.starts_at then
    raise exception 'seat transfer is closed once the session has started'
      using errcode = 'JB023';
  end if;

  if not exists (select 1 from public.profiles where id = p_to_user_id) then
    raise exception 'target member not found' using errcode = 'JB008';
  end if;

  if p_to_user_id is not distinct from v_old.user_id then
    raise exception 'cannot transfer a seat to its own holder' using errcode = 'JB021';
  end if;

  select id, status into v_target_id, v_target_status
    from public.participants
   where session_id = v_session_id and user_id = p_to_user_id;
  if v_target_status in ('confirmed', 'waiting_list') then
    raise exception 'target already has a seat on this session' using errcode = 'JB021';
  end if;

  -- A cancelled row can still own a live usage (a cancel that kept its quota
  -- consumed). Reviving it as a premium replacement would put a second claim
  -- on that unit, and a later refund-eligible cancel would hand it back.
  -- Refuse; the usage is left untouched.
  if v_target_id is not null and exists (
       select 1 from public.membership_usages
        where participant_id = v_target_id and refunded_at is null) then
    raise exception 'target has a live quota usage on this session'
      using errcode = 'JB021';
  end if;

  -- Insert, or revive the target's cancelled row (UNIQUE (session_id,
  -- user_id)). The revive resets every per-row field so nothing from the
  -- earlier registration leaks into the replacement.
  insert into public.participants
    (session_id, user_id, status, registered_at, consented_at, is_premium,
     membership_id, paid_at, paid_by_user_id, added_by, bumped_at,
     checked_in_at, replaced_by, cancelled_at, no_show_at)
  values
    (v_session_id, p_to_user_id, 'confirmed', clock_timestamp(), null,
     v_old.is_premium, v_old.membership_id, v_old.paid_at, v_old.user_id, v_user,
     null, null, null, null, null)
  on conflict (session_id, user_id) do update
    set status = excluded.status,
        registered_at = excluded.registered_at,
        consented_at = excluded.consented_at,
        is_premium = excluded.is_premium,
        membership_id = excluded.membership_id,
        paid_at = excluded.paid_at,
        paid_by_user_id = excluded.paid_by_user_id,
        added_by = excluded.added_by,
        bumped_at = excluded.bumped_at,
        checked_in_at = excluded.checked_in_at,
        replaced_by = excluded.replaced_by,
        cancelled_at = excluded.cancelled_at,
        no_show_at = excluded.no_show_at
  returning * into v_new;

  update public.participants
     set status = 'cancelled',
         cancelled_at = now(),
         replaced_by = v_new.id
   where id = v_old.id;

  return v_new;
end;
$$;

revoke execute on function public.transfer_participation(uuid, uuid) from public;
revoke execute on function public.transfer_participation(uuid, uuid) from anon;
grant execute on function public.transfer_participation(uuid, uuid) to authenticated;

create or replace function public.adjust_session_capacity(
  p_session_id uuid,
  p_coach_count int
)
returns public.sessions
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_session public.sessions;
  v_new_max int;
  v_confirmed int;
  v_old_coach_count int;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'adjust_session_capacity requires read committed isolation, got %',
      current_setting('transaction_isolation') using errcode = 'JB006';
  end if;

  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = 'JB004';
  end if;

  if not public.is_session_host(p_session_id) then
    raise exception 'not authorized' using errcode = 'JB007';
  end if;

  perform pg_advisory_xact_lock(public.session_lock_key(p_session_id));

  select * into v_session from public.sessions
   where id = p_session_id for update;
  if not found then
    raise exception 'session not found' using errcode = 'JB008';
  end if;

  if v_session.kind <> 'drilling'
     or v_session.status not in ('draft', 'scheduled', 'live') then
    raise exception 'capacity can only be adjusted on a draft, scheduled or live drilling session'
      using errcode = 'JB026';
  end if;

  if p_coach_count is null or p_coach_count < 1 then
    raise exception 'coach_count must be at least 1' using errcode = 'JB011';
  end if;

  if p_coach_count = v_session.coach_count then
    return v_session;
  end if;

  v_old_coach_count := v_session.coach_count;
  v_new_max := p_coach_count * v_session.seats_per_coach;

  if p_coach_count < v_session.coach_count then
    select count(*) into v_confirmed
      from public.participants
     where session_id = p_session_id and status = 'confirmed';
    if v_new_max < v_confirmed then
      raise exception 'new capacity % is below the % confirmed participants',
        v_new_max, v_confirmed using errcode = 'JB024';
    end if;

    if exists (
      select 1 from public.courts
       where session_id = p_session_id
         and court_number > p_coach_count
         and status <> 'idle'
    ) then
      raise exception 'a court that would be removed is not idle' using errcode = 'JB025';
    end if;
  end if;

  update public.sessions
     set coach_count = p_coach_count,
         max_participants = v_new_max,
         court_count = p_coach_count
   where id = p_session_id
  returning * into v_session;

  if p_coach_count > v_old_coach_count then
    -- Raise: fill in every missing number up to the new count. Nothing is
    -- deleted, even a court numbered above the new count (gapped numbers).
    insert into public.courts (session_id, court_number)
    select p_session_id, n
      from generate_series(1, p_coach_count) n
     where not exists (
       select 1 from public.courts c
        where c.session_id = p_session_id and c.court_number = n);
  else
    -- Lower: remove the courts beyond the new count (all idle, checked above).
    delete from public.courts
     where session_id = p_session_id and court_number > p_coach_count;
  end if;

  if v_session.status in ('scheduled', 'live') then
    select count(*) into v_confirmed
      from public.participants
     where session_id = p_session_id and status = 'confirmed';

    if v_confirmed < v_session.max_participants then
      update public.participants
         set status = 'confirmed'
       where id in (
         select id from public.participants
          where session_id = p_session_id and status = 'waiting_list'
          order by is_premium desc, registered_at, id
          limit v_session.max_participants - v_confirmed
       );
    end if;
  end if;

  return v_session;
end;
$$;

revoke execute on function public.adjust_session_capacity(uuid, int) from public;
revoke execute on function public.adjust_session_capacity(uuid, int) from anon;
grant execute on function public.adjust_session_capacity(uuid, int) to authenticated;
