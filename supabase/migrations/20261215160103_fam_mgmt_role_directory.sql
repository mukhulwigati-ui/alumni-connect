-- Draft, after role-foundation and role-management. Read endpoints only.
begin;
create function fam_private.management_members(sid uuid, page_offset integer default 0)
returns table(user_id uuid, display_name text, management_role text)
language plpgsql stable security definer set search_path='' as $$
declare caller_role text := fam_private.management_role(sid);
begin
 if caller_role is null or caller_role not in ('super_admin','admin') then
   raise exception 'Forbidden' using errcode='42501';
 end if;
 return query select m.user_id,m.display_name::text,coalesce(a.management_role,'member')
 from public.memberships m left join public.fam_admins a on a.school_id=m.school_id and a.user_id=m.user_id
 where m.school_id=sid and m.status='approved' and m.user_id<>auth.uid()
 and (caller_role='super_admin' or a.management_role is null or a.management_role='moderator')
 order by m.display_name,m.user_id limit 30 offset greatest(coalesce(page_offset,0),0);
end;
$$;
create function fam_private.management_audit(sid uuid, before_id bigint default null)
returns table(id bigint, actor_id uuid, target_id uuid, previous_role text, new_role text, reason text, changed_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if fam_private.management_role(sid) is distinct from 'super_admin' then
   raise exception 'Forbidden' using errcode='42501';
 end if;
 return query select a.id,a.actor_id,a.target_id,a.previous_role,a.new_role,a.reason,a.changed_at
 from fam_private.management_role_audit a where a.school_id=sid and (before_id is null or a.id<before_id)
 order by a.id desc limit 30;
end;
$$;
create function public.fam_management_members(sid uuid,page_offset integer default 0)
returns table(user_id uuid,display_name text,management_role text)
language sql stable security invoker set search_path='' as $$
 select * from fam_private.management_members(sid,page_offset);
$$;
create function public.fam_management_audit(sid uuid,before_id bigint default null)
returns table(id bigint,actor_id uuid,target_id uuid,previous_role text,new_role text,reason text,changed_at timestamptz)
language sql stable security invoker set search_path='' as $$
 select * from fam_private.management_audit(sid,before_id);
$$;
revoke all on function fam_private.management_members(uuid,integer),fam_private.management_audit(uuid,bigint),public.fam_management_members(uuid,integer),public.fam_management_audit(uuid,bigint) from public,anon,authenticated;
grant execute on function fam_private.management_members(uuid,integer),fam_private.management_audit(uuid,bigint),public.fam_management_members(uuid,integer),public.fam_management_audit(uuid,bigint) to authenticated;
commit;
