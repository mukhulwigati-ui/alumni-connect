-- RBAC foundation; not a replacement for existing authorization gates.
begin;
alter table public.fam_admins add column management_role text not null default 'admin'
  check (management_role in ('super_admin','admin','moderator'));
alter table public.fam_admins enable row level security;
revoke all on public.fam_admins from public, anon, authenticated;

create function fam_private.management_role(sid uuid)
returns text language sql stable security definer set search_path = '' as $$
  select a.management_role from public.fam_admins a
  join public.memberships m on m.school_id=a.school_id and m.user_id=a.user_id
  where a.school_id=sid and a.user_id=auth.uid() and m.status='approved';
$$;
revoke all on function fam_private.management_role(uuid) from public, anon, authenticated;
grant execute on function fam_private.management_role(uuid) to authenticated;

create function public.fam_management_role(sid uuid)
returns text language sql stable security invoker set search_path = '' as $$
  select fam_private.management_role(sid);
$$;
revoke all on function public.fam_management_role(uuid) from public, anon, authenticated;
grant execute on function public.fam_management_role(uuid) to authenticated;

-- Moderators must never inherit legacy administrator privileges.
create or replace function fam_private.fam_is_admin(sid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(fam_private.management_role(sid) in ('super_admin','admin'),false);
$$;
revoke all on function fam_private.fam_is_admin(uuid) from public, anon, authenticated;
grant execute on function fam_private.fam_is_admin(uuid) to authenticated;

-- Existing administrators keep their existing role. Bootstrap a verified
-- super administrator separately, through an authorized operator only.
-- No client-facing role mutation is exposed by this foundation.
commit;
