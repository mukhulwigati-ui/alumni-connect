-- Preview only. Preserve existing membership and post RLS; reuse native badge
-- and impression RPCs rather than granting a new privileged operation.
create function public.fam_web_feed_authors(sid uuid, target_ids uuid[])
returns table(user_id uuid,display_name text,management_role text)
language sql stable security invoker set search_path='' as $$
 select m.user_id,m.display_name,b.management_role
 from public.memberships m
 left join public.fam_feed_management_badges(sid,target_ids) b on b.user_id=m.user_id
 where sid='7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
 and public.is_approved_member(sid) and m.school_id=sid and m.status='approved'
 and cardinality(target_ids) between 1 and 21 and m.user_id=any(target_ids);
$$;
revoke all on function public.fam_web_feed_authors(uuid,uuid[]) from public,anon;
grant execute on function public.fam_web_feed_authors(uuid,uuid[]) to authenticated;

create function public.fam_web_record_views(sid uuid,ids uuid[])
returns table(post_id uuid,view_count bigint)
language plpgsql security invoker set search_path='' as $$
begin
 if sid is distinct from '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
 or auth.uid() is null or not public.is_approved_member(sid)
 or coalesce(cardinality(ids),0) not between 1 and 20
 or coalesce(public.fam_quota_mode(),4) >= 2 then return; end if;
 return query select v.post_id,v.view_count from public.fam_record_post_views(array(
  select p.id from public.posts p where p.school_id=sid and p.id=any(ids)
  and p.author_id<>auth.uid()
 )) v;
end;
$$;
revoke all on function public.fam_web_record_views(uuid,uuid[]) from public,anon;
grant execute on function public.fam_web_record_views(uuid,uuid[]) to authenticated;

create function public.fam_web_record_comment_views(sid uuid,ids uuid[])
returns table(comment_id uuid,view_count bigint)
language plpgsql security invoker set search_path='' as $$
begin
 if sid is distinct from '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
 or auth.uid() is null or not public.is_approved_member(sid)
 or coalesce(cardinality(ids),0) not between 1 and 20
 or coalesce(public.fam_quota_mode(),4) >= 2 then return; end if;
 return query select v.comment_id,v.view_count from public.fam_record_comment_views(array(
  select c.id from public.post_comments c join public.posts p on p.id=c.post_id
  where p.school_id=sid and c.id=any(ids) and c.author_id<>auth.uid()
  and c.body<>'[Komentar dihapus oleh pengelola]'
 )) v;
end;
$$;
revoke all on function public.fam_web_record_comment_views(uuid,uuid[]) from public,anon;
grant execute on function public.fam_web_record_comment_views(uuid,uuid[]) to authenticated;
