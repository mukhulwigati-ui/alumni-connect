-- Bootstrap the first Super Admin for the verified owner account. Promotes only if
-- the user is an approved member AND already a FAM admin of the school AND the
-- member name matches the owner. Otherwise nothing changes and a warning is raised.
-- Safe to re-run: it never demotes and never touches other users.
-- Rollback: select public-role change by another super admin, or
--   update public.fam_admins set management_role='admin' where user_id='295f71fb-e4ea-48b0-b0ed-8105a4d5308f';
begin;
do $$
declare
  sid constant uuid := '7612b62c-9db4-46a8-8fb2-77be080e25d1';
  uid constant uuid := '295f71fb-e4ea-48b0-b0ed-8105a4d5308f';
  prev text;
begin
  select a.management_role into prev
  from public.fam_admins a
  join public.memberships m on m.school_id = a.school_id and m.user_id = a.user_id
  where a.school_id = sid and a.user_id = uid and m.status = 'approved'
    and m.display_name ilike '%ilham%';
  if not found then
    raise warning 'Super admin bootstrap skipped: owner identity, approved membership or existing admin right not verified';
  elsif prev = 'super_admin' then
    raise notice 'Owner is already super_admin';
  else
    update public.fam_admins set management_role = 'super_admin' where school_id = sid and user_id = uid;
    insert into fam_private.management_role_audit(school_id, actor_id, target_id, previous_role, new_role, reason)
    values (sid, uid, uid, prev, 'super_admin', 'Verified owner bootstrap migration');
  end if;
end;
$$;
commit;
