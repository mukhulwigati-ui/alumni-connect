begin;
create table if not exists public.fam_admins (
 school_id uuid not null,
 user_id uuid not null references auth.users(id) on delete cascade,
 primary key(school_id,user_id)
);
alter table public.fam_admins enable row level security;
revoke all on public.fam_admins from public,anon,authenticated;
insert into public.fam_admins(school_id,user_id)
select school_id,user_id from public.memberships
where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and user_id='295f71fb-e4ea-48b0-b0ed-8105a4d5308f' and status='approved'
on conflict do nothing;
create table if not exists public.fam_admin_audit (
 id bigint generated always as identity primary key,
 school_id uuid not null,
 actor_id uuid not null,
 target_id uuid not null,
 old_status text not null,
 new_status text not null,
 created_at timestamptz not null default now()
);
alter table public.fam_admin_audit enable row level security;
revoke all on public.fam_admin_audit from public,anon,authenticated;
create or replace function public.fam_is_admin(sid uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.fam_admins a join public.memberships m on m.school_id=a.school_id and m.user_id=a.user_id where a.school_id=sid and a.user_id=auth.uid() and m.status='approved');
$$;
create or replace function public.fam_pending(sid uuid, page_offset integer default 0)
returns table(user_id uuid,display_name text,graduation_year integer,city text,profession text)
language plpgsql security definer set search_path='' as $$
begin
 if not public.fam_is_admin(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 return query select m.user_id,m.display_name,m.graduation_year,m.city,m.profession from public.memberships m where m.school_id=sid and m.status='pending' order by m.display_name,m.user_id limit 30 offset greatest(page_offset,0);
end;
$$;
create or replace function public.fam_decide(sid uuid,target uuid,decision text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.fam_is_admin(sid) or target=auth.uid() or decision is null or decision not in ('approved','rejected') then raise exception 'Forbidden' using errcode='42501'; end if;
 update public.memberships m set status=decision where m.school_id=sid and m.user_id=target and m.status='pending';
 if not found then raise exception 'Application no longer pending'; end if;
 insert into public.fam_admin_audit(school_id,actor_id,target_id,old_status,new_status) values(sid,auth.uid(),target,'pending',decision);
end;
$$;
revoke all on function public.fam_is_admin(uuid),public.fam_pending(uuid,integer),public.fam_decide(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.fam_is_admin(uuid),public.fam_pending(uuid,integer),public.fam_decide(uuid,uuid,text) to authenticated;
commit;
