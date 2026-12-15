-- Draft: apply after role-foundation.sql in a controlled test environment.
begin;
create table fam_private.management_role_audit (
 id bigint generated always as identity primary key,
 school_id uuid not null, actor_id uuid not null, target_id uuid not null,
 previous_role text, new_role text, reason text not null,
 changed_at timestamptz not null default now()
);
alter table fam_private.management_role_audit enable row level security;
revoke all on fam_private.management_role_audit from public, anon, authenticated;

create function fam_private.change_management_role(sid uuid, target_id uuid, requested_role text, reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid(); actor_role text; old_role text;
begin
 if actor is null or sid is null or target_id is null or actor = target_id then
   raise exception 'Forbidden' using errcode='42501';
 end if;
 if requested_role is null or requested_role not in ('super_admin','admin','moderator','member')
    or reason is null or char_length(btrim(reason)) not between 8 and 240 then
   raise exception 'Invalid role change' using errcode='22023';
 end if;
 -- Serialize role changes including concurrent removals.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(sid::text, 0));
 actor_role := fam_private.management_role(sid);
 select a.management_role into old_role from public.fam_admins a
   where a.school_id=sid and a.user_id=target_id;
 if actor_role is distinct from 'super_admin' and
    not coalesce(actor_role='admin' and requested_role in ('moderator','member')
      and (old_role is null or old_role='moderator'),false) then
   raise exception 'Forbidden' using errcode='42501';
 end if;
 if not exists(select 1 from public.memberships m where m.school_id=sid
   and m.user_id=target_id and m.status='approved') then
   raise exception 'Target must be approved' using errcode='22023';
 end if;
 if old_role='super_admin' and requested_role <> 'super_admin' and
    not exists(select 1 from public.fam_admins a join public.memberships m
      on m.school_id=a.school_id and m.user_id=a.user_id
      where a.school_id=sid and a.user_id<>target_id and a.management_role='super_admin'
        and m.status='approved') then
   raise exception 'Last super admin cannot be removed' using errcode='42501';
 end if;
 if coalesce(old_role,'member')=requested_role then return; end if;
 if requested_role='member' then
   delete from public.fam_admins a where a.school_id=sid and a.user_id=target_id;
 else
   insert into public.fam_admins(school_id,user_id,management_role)
   values(sid,target_id,requested_role)
   on conflict(school_id,user_id) do update set management_role=excluded.management_role;
 end if;
 insert into fam_private.management_role_audit(school_id,actor_id,target_id,previous_role,new_role,reason)
 values(sid,actor,target_id,coalesce(old_role,'member'),requested_role,btrim(reason));
end;
$$;
revoke all on function fam_private.change_management_role(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function fam_private.change_management_role(uuid,uuid,text,text) to authenticated;
create function public.fam_change_management_role(sid uuid,target_id uuid,requested_role text,reason text)
returns void language sql security invoker set search_path='' as $$
 select fam_private.change_management_role(sid,target_id,requested_role,reason);
$$;
revoke all on function public.fam_change_management_role(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.fam_change_management_role(uuid,uuid,text,text) to authenticated;
commit;
