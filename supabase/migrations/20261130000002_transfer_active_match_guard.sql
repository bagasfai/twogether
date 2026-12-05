-- transfer_participation refuses a seat whose holder is in a scheduled or
-- in-progress match (JB027). The transfer cancels the old row, and a
-- cancelled player left in a live match is wrong on the court board and in
-- rotation. Hosts keep their override: cancel or complete the match with the
-- existing controls, then transfer. The guard covers the member path too.
--
-- Race-free: guard_match_player locks the participant row FOR UPDATE before
-- its match_players insert, and this function reads the seat FOR UPDATE
-- before the check. A concurrent create_match either commits first and is
-- seen here, or waits for this transaction and then finds the row cancelled
-- with checked_in_at cleared (the participants trigger nulls it when a row
-- leaves confirmed), so guard_match_player refuses it with JB005.
--
-- Body is that of 20261130000001 plus the guard after the JB022 check, so it
-- runs before any write. Signature and grants are unchanged.
--
-- Errors: JB004 anon, JB006 isolation, JB007 not owner or host, JB008 seat or
-- target not found, JB021 target already on the session, JB022 seat not
-- confirmed, JB023 member after starts_at or session not scheduled / live,
-- JB027 seat holder is in a scheduled or in-progress match.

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

  if exists (
    select 1 from public.match_players mp
      join public.matches m on m.id = mp.match_id
     where mp.participant_id = v_old.id
       and m.status in ('scheduled', 'in_progress')
  ) then
    raise exception 'seat holder is in an active match' using errcode = 'JB027';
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
