begin;
create table if not exists public.fam_post_audit (
 id bigint generated always as identity primary key,
 school_id uuid not null, actor_id uuid not null, post_id uuid not null,
 action text not null, created_at timestamptz not null default now()
);
alter table public.fam_post_audit enable row level security;
revoke all on public.fam_post_audit from public,anon,authenticated;
create or replace function public.fam_manage_post(pid uuid, action text, new_body text default null)
returns void language plpgsql security definer set search_path='' as $$
declare p public.posts%rowtype;
begin
 select * into p from public.posts where id=pid for update;
 if not found or auth.uid() is null then raise exception 'Forbidden' using errcode='42501'; end if;
 if not exists(select 1 from public.memberships m where m.school_id=p.school_id and m.user_id=auth.uid() and m.status='approved') then raise exception 'Forbidden' using errcode='42501'; end if;
 if action='edit' and p.author_id=auth.uid() and char_length(trim(new_body)) between 1 and 5000 then
 update public.posts set body=trim(new_body) where id=pid;
 elsif action='delete' and (p.author_id=auth.uid() or public.fam_is_admin(p.school_id)) then
 delete from public.posts where id=pid;
 else raise exception 'Forbidden or invalid input' using errcode='42501';
 end if;
 insert into public.fam_post_audit(school_id,actor_id,post_id,action) values(p.school_id,auth.uid(),pid,action);
end;
$$;
revoke all on function public.fam_manage_post(uuid,text,text) from public,anon,authenticated;
grant execute on function public.fam_manage_post(uuid,text,text) to authenticated;
commit;
