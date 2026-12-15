begin;
create function fam_private.profile_management_badge(sid uuid,target_id uuid)
returns text language sql stable security definer set search_path='' as $$
 select a.management_role from public.fam_admins a
 join public.memberships m on m.school_id=a.school_id and m.user_id=a.user_id
 where a.school_id=sid and a.user_id=target_id and m.status='approved'
 and auth.uid() is not null and fam_private.is_approved_member(sid)
 and (target_id=auth.uid() or fam_private.member_visible(sid,target_id,true));
$$;
create function public.fam_profile_management_badge(sid uuid,target_id uuid)
returns text language sql stable security invoker set search_path='' as $$
 select fam_private.profile_management_badge(sid,target_id);
$$;
revoke all on function fam_private.profile_management_badge(uuid,uuid),public.fam_profile_management_badge(uuid,uuid) from public,anon,authenticated;
grant execute on function fam_private.profile_management_badge(uuid,uuid),public.fam_profile_management_badge(uuid,uuid) to authenticated;
commit;
