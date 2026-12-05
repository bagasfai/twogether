begin;
select plan(10);

select ok(
  exists (
    select 1 from pg_trigger
     where tgrelid = t.rel
       and tgfoid = 'public.set_updated_at()'::regprocedure
       and not tgisinternal
       and tgenabled <> 'D'
       and (tgtype & 2) <> 0
       and (tgtype & 16) <> 0
  ),
  format('%s has a BEFORE UPDATE set_updated_at trigger', t.rel)
)
from (values
  ('public.announcements'::regclass),
  ('public.courts'::regclass),
  ('public.galleries'::regclass),
  ('public.guest_attributes'::regclass),
  ('public.matches'::regclass),
  ('public.membership_plans'::regclass),
  ('public.participants'::regclass),
  ('public.profiles'::regclass),
  ('public.profiles_private'::regclass),
  ('public.sessions'::regclass)
) as t(rel);

select * from finish();
rollback;
