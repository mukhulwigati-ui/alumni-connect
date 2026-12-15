-- Management summary, scoped to the caller's approved community membership.
begin;
create function fam_private.management_summary(sid uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text := fam_private.management_role(sid); result jsonb;
begin
 if r is null or r not in ('super_admin','admin','moderator') then
   raise exception 'Forbidden' using errcode='42501';
 end if;
 select jsonb_build_object(
   'open_reports',(select count(*) from public.fam_reports f where f.school_id=sid and f.resolved_at is null),
   'my_resolved_7d',(select count(*) from public.fam_reports f where f.school_id=sid and f.resolved_by=auth.uid() and f.resolved_at>=now()-interval '7 days')
 ) into result;
 if r in ('super_admin','admin') then
   result := result || jsonb_build_object(
     'approved',(select count(*) from public.memberships m where m.school_id=sid and m.status='approved'),
     'pending',(select count(*) from public.memberships m where m.school_id=sid and m.status='pending'),
     'posts_7d',(select count(*) from public.posts p where p.school_id=sid and p.created_at>=now()-interval '7 days')
   );
 end if;
 return result;
end;
$$;
create function public.fam_management_summary(sid uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select fam_private.management_summary(sid);
$$;
revoke all on function fam_private.management_summary(uuid),public.fam_management_summary(uuid) from public,anon,authenticated;
grant execute on function fam_private.management_summary(uuid),public.fam_management_summary(uuid) to authenticated;
commit;
