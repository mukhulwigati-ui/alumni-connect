-- Batch lookup for compact badges. Run after profile-badge.sql.
begin;
create function fam_private.feed_management_badges(sid uuid, target_ids uuid[])
returns table(user_id uuid, management_role text)
language sql stable security definer set search_path='' as $$
 select a.user_id,a.management_role
 from public.fam_admins a
 join public.memberships m on m.school_id=a.school_id and m.user_id=a.user_id
 where a.school_id=sid and a.user_id=any(target_ids)
 and coalesce(cardinality(target_ids),0) between 1 and 100
 and m.status='approved' and auth.uid() is not null
 and fam_private.is_approved_member(sid)
 and (a.user_id=auth.uid() or fam_private.member_visible(sid,a.user_id,true));
$$;
create function public.fam_feed_management_badges(sid uuid,target_ids uuid[])
returns table(user_id uuid,management_role text)
language sql stable security invoker set search_path='' as $$
 select * from fam_private.feed_management_badges(sid,target_ids);
$$;
revoke all on function fam_private.feed_management_badges(uuid,uuid[]),public.fam_feed_management_badges(uuid,uuid[]) from public,anon,authenticated;
grant execute on function fam_private.feed_management_badges(uuid,uuid[]),public.fam_feed_management_badges(uuid,uuid[]) to authenticated;
commit;
