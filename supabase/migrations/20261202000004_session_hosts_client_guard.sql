-- 20261202000001 made session_hosts.user_id nullable for anonymized host rows.
-- Only delete_account writes those rows. Clients may not insert id or
-- anonymized_at, and an owner may not insert or update a row to a null user.

revoke insert on public.session_hosts from authenticated;
grant insert (session_id, user_id, role, added_at) on public.session_hosts to authenticated;

drop policy session_hosts_insert_owner on public.session_hosts;
create policy session_hosts_insert_owner on public.session_hosts
  for insert to authenticated
  with check (public.is_session_owner(session_id) and user_id is not null);

drop policy session_hosts_update_owner on public.session_hosts;
create policy session_hosts_update_owner on public.session_hosts
  for update to authenticated
  using (public.is_session_owner(session_id))
  with check (public.is_session_owner(session_id) and user_id is not null);
