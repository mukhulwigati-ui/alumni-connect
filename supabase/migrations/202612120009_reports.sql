begin;
create table public.fam_reports (
 id bigint generated always as identity primary key,
 school_id uuid not null,
 post_id uuid not null references public.posts(id) on delete cascade,
 reporter_id uuid not null references auth.users(id) on delete cascade,
 reason text not null check(char_length(reason) between 1 and 500),
 created_at timestamptz not null default now(),
 resolved_at timestamptz,
 resolved_by uuid,
 unique(post_id,reporter_id)
);
alter table public.fam_reports enable row level security;
revoke all on public.fam_reports from public,anon,authenticated;
create function public.fam_report_post(pid uuid, why text) returns void language plpgsql security definer set search_path='' as $$
begin
 insert into public.fam_reports(school_id,post_id,reporter_id,reason)
 select p.school_id,p.id,auth.uid(),trim(why) from public.posts p join public.memberships m on m.school_id=p.school_id where p.id=pid and m.user_id=auth.uid() and m.status='approved' and p.author_id<>auth.uid()
 on conflict(post_id,reporter_id) do nothing;
end;
$$;
create function public.fam_reports_pending(sid uuid) returns table(id bigint,post_id uuid,reason text,body text) language plpgsql security definer set search_path='' as $$
begin
 if not public.fam_is_admin(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 return query select r.id,r.post_id,r.reason,p.body from public.fam_reports r join public.posts p on p.id=r.post_id where r.school_id=sid and r.resolved_at is null order by r.created_at,r.id limit 30;
end;
$$;
create function public.fam_resolve_report(sid uuid,rid bigint) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.fam_is_admin(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 update public.fam_reports set resolved_at=now(),resolved_by=auth.uid() where school_id=sid and id=rid and resolved_at is null;
end;
$$;
revoke all on function public.fam_report_post(uuid,text),public.fam_reports_pending(uuid),public.fam_resolve_report(uuid,bigint) from public,anon,authenticated;
grant execute on function public.fam_report_post(uuid,text),public.fam_reports_pending(uuid),public.fam_resolve_report(uuid,bigint) to authenticated;
commit;
