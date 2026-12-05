-- Account deletion: history rows survive their person. FKs to profiles become
-- `on delete set null`, and rows that belonged to a deleted account are marked
-- with anonymized_at. Clients get no UPDATE grant on anonymized_at.

alter table public.participants
  add column anonymized_at timestamptz;

alter table public.participants
  drop constraint participants_member_xor_guest,
  add constraint participants_member_guest_or_former check (
    (user_id is not null and guest_name is null and anonymized_at is null)
    or (user_id is null and guest_name is not null and anonymized_at is null)
    or (user_id is null and guest_name is null and anonymized_at is not null)
  );

alter table public.participants
  drop constraint participants_registered_by_fkey,
  add constraint participants_registered_by_fkey
    foreign key (registered_by) references public.profiles (id) on delete set null;

alter table public.memberships
  alter column user_id drop not null,
  add column anonymized_at timestamptz;

alter table public.memberships
  drop constraint memberships_user_id_fkey,
  add constraint memberships_user_id_fkey
    foreign key (user_id) references public.profiles (id) on delete set null;

alter table public.announcements
  alter column created_by drop not null;

alter table public.announcements
  drop constraint announcements_created_by_fkey,
  add constraint announcements_created_by_fkey
    foreign key (created_by) references public.profiles (id) on delete set null;

alter table public.gallery_photos
  drop constraint gallery_photos_uploaded_by_fkey,
  add constraint gallery_photos_uploaded_by_fkey
    foreign key (uploaded_by) references public.profiles (id) on delete set null;

alter table public.member_levels
  drop constraint member_levels_set_by_fkey,
  add constraint member_levels_set_by_fkey
    foreign key (set_by) references public.profiles (id) on delete set null;

alter table public.session_hosts
  add column id uuid not null default gen_random_uuid(),
  add column anonymized_at timestamptz;

alter table public.session_hosts
  drop constraint session_hosts_pkey,
  add constraint session_hosts_pkey primary key (id),
  add constraint session_hosts_session_id_user_id_key unique (session_id, user_id);

alter table public.session_hosts
  alter column user_id drop not null;

alter table public.session_hosts
  drop constraint session_hosts_user_id_fkey,
  add constraint session_hosts_user_id_fkey
    foreign key (user_id) references public.profiles (id) on delete set null;

revoke update on public.session_hosts from authenticated;
grant update (session_id, user_id, role, added_at) on public.session_hosts to authenticated;
