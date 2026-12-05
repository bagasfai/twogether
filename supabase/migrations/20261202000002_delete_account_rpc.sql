-- delete_account (docs/superpowers/specs/2026-12-02-account-deletion-data-export-design.md,
-- "RPC delete_account"). Runs before auth.admin.deleteUser: it cancels the
-- user's upcoming registrations, forfeits their memberships and detaches the
-- rows that stay as history, then returns the avatar object names the caller
-- deletes from Storage.
--
-- Authorization runs before any lock (20261130000001_pre_lock_authorization).
-- The blockers raise before anything changes: JB028 owner of a draft,
-- scheduled or live session; JB029 last admin; JB030 active registration in a
-- live session. JB031 means the account changed mid-delete; retry.
--
-- Lock order: every session advisory lock first, in ascending session id
-- order, then the membership rows, the same order as register_for_session.
-- The cancels run while user_id still identifies the rows, so
-- promote_from_waitlist and refund_usage_on_cancel behave exactly as for a
-- cancel_registration (member cutoff rule) or, when an admin deletes the
-- member, a host cancel. After the locks the live check runs again: a session
-- started between the blocker check and the lock is not cancelled from under
-- the players.
--
-- The admin rows are locked FOR NO KEY UPDATE (in id order) before the
-- last-admin check, and the target is demoted to member in the same
-- transaction, so two admin deletes, or a delete racing setUserRole, cannot
-- both pass JB029, and a retry after a failed auth delete no longer counts the target as an admin.
-- NO KEY UPDATE, not UPDATE: it does not conflict with the KEY SHARE locks FK
-- checks take, so a writer that holds a session advisory lock and references
-- an admin (added_by, registered_by) cannot deadlock with this call.
--
-- The set of sessions to lock is read without a lock, so a registration can
-- commit after that read in a session outside the set. Two checks catch it;
-- either raises and the whole call rolls back, and the caller retries. No
-- session outside the ascending set is locked.
-- 1. The memberships forfeit runs before the re-check. register_for_session
--    holds the member's uncancelled membership rows (lock_current_membership)
--    until it commits, so the forfeit waits for any such registration, and the
--    re-check after it (a new read committed snapshot) sees the row: JB031.
--    The re-check also covers guest rows the member registered.
-- 2. The participants detach checks the rows it detaches itself, in the same
--    statement: an active own row in a draft or scheduled session raises
--    JB031, one in a live session JB030. A row committed after that statement
--    keeps user_id = target and is removed by the auth delete's cascade, which
--    runs the delete promotion trigger like any other removed seat.
--
-- A second call for the same user (the auth delete failed after the first
-- call committed) finds nothing to cancel or detach and returns the same
-- avatar names, so the caller can retry.

create or replace function public.delete_account(p_user_id uuid)
returns text[]
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_session_id uuid;
  v_locked uuid[] := '{}';
  v_active_live boolean;
  v_active_upcoming boolean;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'delete_account requires read committed isolation, got %',
      current_setting('transaction_isolation') using errcode = 'JB006';
  end if;

  if v_user is null then
    raise exception 'not authenticated' using errcode = 'JB004';
  end if;

  if p_user_id is distinct from v_user and not public.is_admin() then
    raise exception 'not authorized' using errcode = 'JB007';
  end if;

  if exists (
    select 1
      from public.session_hosts h
      join public.sessions s on s.id = h.session_id
     where h.user_id = p_user_id
       and h.role = 'owner'
       and s.status in ('draft', 'scheduled', 'live')
  ) then
    raise exception 'account owns a draft, scheduled or live session'
      using errcode = 'JB028';
  end if;

  perform 1 from public.profiles where role = 'admin' order by id for no key update;

  if exists (select 1 from public.profiles where id = p_user_id and role = 'admin')
     and not exists (select 1 from public.profiles where role = 'admin' and id <> p_user_id) then
    raise exception 'account is the last admin' using errcode = 'JB029';
  end if;

  update public.profiles
     set role = 'member'
   where id = p_user_id
     and role = 'admin';

  if exists (
    select 1
      from public.participants p
      join public.sessions s on s.id = p.session_id
     where p.user_id = p_user_id
       and p.status in ('confirmed', 'waiting_list')
       and s.status = 'live'
  ) then
    raise exception 'account has an active registration in a live session'
      using errcode = 'JB030';
  end if;

  for v_session_id in
    select distinct p.session_id
      from public.participants p
      join public.sessions s on s.id = p.session_id
     where p.status in ('confirmed', 'waiting_list')
       and s.status in ('draft', 'scheduled')
       and (p.user_id = p_user_id
            or (p.user_id is null and p.registered_by = p_user_id))
     order by p.session_id
  loop
    perform pg_advisory_xact_lock(public.session_lock_key(v_session_id));
    v_locked := v_locked || v_session_id;
  end loop;

  if exists (
    select 1
      from public.participants p
      join public.sessions s on s.id = p.session_id
     where p.user_id = p_user_id
       and p.status in ('confirmed', 'waiting_list')
       and s.status = 'live'
  ) then
    raise exception 'account has an active registration in a live session'
      using errcode = 'JB030';
  end if;

  update public.participants p
     set status = 'cancelled',
         cancelled_at = now(),
         checked_in_at = null
    from public.sessions s
   where s.id = p.session_id
     and p.session_id = any (v_locked)
     and s.status in ('draft', 'scheduled')
     and p.status in ('confirmed', 'waiting_list')
     and (p.user_id = p_user_id
          or (p.user_id is null and p.registered_by = p_user_id));

  update public.memberships
     set cancelled_at = now()
   where user_id = p_user_id
     and cancelled_at is null;

  if exists (
    select 1
      from public.participants p
      join public.sessions s on s.id = p.session_id
     where p.status in ('confirmed', 'waiting_list')
       and s.status in ('draft', 'scheduled')
       and (p.user_id = p_user_id
            or (p.user_id is null and p.registered_by = p_user_id))
  ) then
    raise exception 'account gained an upcoming registration while being deleted'
      using errcode = 'JB031';
  end if;

  with detached as (
    update public.participants
       set user_id = null,
           anonymized_at = now()
     where user_id = p_user_id
    returning session_id, status
  )
  select coalesce(bool_or(s.status = 'live'), false),
         coalesce(bool_or(s.status in ('draft', 'scheduled')), false)
    into v_active_live, v_active_upcoming
    from detached d
    join public.sessions s on s.id = d.session_id
   where d.status in ('confirmed', 'waiting_list')
     and s.status in ('draft', 'scheduled', 'live');

  if v_active_live then
    raise exception 'account has an active registration in a live session'
      using errcode = 'JB030';
  end if;
  if v_active_upcoming then
    raise exception 'account gained an upcoming registration while being deleted'
      using errcode = 'JB031';
  end if;

  update public.memberships
     set user_id = null,
         anonymized_at = now()
   where user_id = p_user_id;

  update public.session_hosts h
     set user_id = null,
         anonymized_at = now()
    from public.sessions s
   where s.id = h.session_id
     and h.user_id = p_user_id
     and s.status in ('completed', 'cancelled');

  delete from public.session_hosts
   where user_id = p_user_id;

  update storage.objects
     set owner = null,
         owner_id = null
   where (owner = p_user_id or owner_id = p_user_id::text)
     and bucket_id <> 'avatars';

  return array(
    select name
      from storage.objects
     where bucket_id = 'avatars'
       and name like p_user_id::text || '/%'
     order by name
  );
end;
$$;

revoke execute on function public.delete_account(uuid) from public;
revoke execute on function public.delete_account(uuid) from anon;
grant execute on function public.delete_account(uuid) to authenticated;
