-- Draft: comment reporting and moderation, after moderation.sql.
begin;
create table fam_private.comment_reports (
 id bigint generated always as identity primary key,
 school_id uuid not null,
 comment_id uuid not null references public.post_comments(id) on delete cascade,
 reporter_id uuid not null,
 reason text not null check (char_length(reason) between 8 and 500),
 created_at timestamptz not null default now(),
 resolved_at timestamptz,
 resolved_by uuid,
 unique(comment_id,reporter_id)
);
alter table fam_private.comment_reports enable row level security;
revoke all on fam_private.comment_reports from public,anon,authenticated;
create index comment_reports_queue on fam_private.comment_reports(school_id,created_at,id) where resolved_at is null;
create table fam_private.comment_moderation_audit (
 id bigint generated always as identity primary key,
 school_id uuid not null, actor_id uuid not null, comment_id uuid not null,
 report_id bigint not null, action text not null check (action in ('resolve','remove')),
 created_at timestamptz not null default now()
);
alter table fam_private.comment_moderation_audit enable row level security;
revoke all on fam_private.comment_moderation_audit from public,anon,authenticated;

create function fam_private.report_comment(cid uuid, why text)
returns void language plpgsql security definer set search_path='' as $$
declare sid uuid;
begin
 if auth.uid() is null or why is null or char_length(btrim(why)) not between 8 and 500 then
   raise exception 'Invalid report' using errcode='22023';
 end if;
 select p.school_id into sid from public.post_comments c join public.posts p on p.id=c.post_id
 where c.id=cid and c.author_id<>auth.uid()
 and fam_private.is_approved_member(p.school_id)
 and fam_private.member_visible(p.school_id,c.author_id,true)
 and fam_private.member_visible(p.school_id,p.author_id,true);
 if not found then raise exception 'Forbidden' using errcode='42501'; end if;
 insert into fam_private.comment_reports(school_id,comment_id,reporter_id,reason)
 values(sid,cid,auth.uid(),btrim(why)) on conflict(comment_id,reporter_id) do nothing;
end;
$$;
create function fam_private.pending_comment_reports(sid uuid)
returns table(id bigint,comment_id uuid,post_id uuid,reason text,body text)
language plpgsql stable security definer set search_path='' as $$
begin
 if not fam_private.can_moderate(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 return query select r.id,c.id,c.post_id,r.reason,c.body
 from fam_private.comment_reports r join public.post_comments c on c.id=r.comment_id
 join public.posts p on p.id=c.post_id and p.school_id=r.school_id
 where r.school_id=sid and r.resolved_at is null order by r.created_at,r.id limit 30;
end;
$$;
create function fam_private.act_comment_report(sid uuid,rid bigint,decision text)
returns void language plpgsql security definer set search_path='' as $$
declare target uuid;
begin
 if not fam_private.can_moderate(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 if decision is null or decision not in ('resolve','remove') then raise exception 'Invalid action' using errcode='22023'; end if;
 select r.comment_id into target from fam_private.comment_reports r
 join public.post_comments c on c.id=r.comment_id join public.posts p on p.id=c.post_id
 where r.id=rid and r.school_id=sid and p.school_id=sid and r.resolved_at is null for update of r;
 if not found then raise exception 'Report unavailable' using errcode='22023'; end if;
 if decision='remove' then
   -- Preserve reply chains: replace body rather than cascade-delete children.
   update public.post_comments c set body='[Komentar dihapus oleh pengelola]'
   where c.id=target and exists(select 1 from public.posts p where p.id=c.post_id and p.school_id=sid);
   if not found then raise exception 'Comment unavailable' using errcode='22023'; end if;
   update fam_private.comment_reports set resolved_at=now(),resolved_by=auth.uid()
   where school_id=sid and comment_id=target and resolved_at is null;
 else
   update fam_private.comment_reports set resolved_at=now(),resolved_by=auth.uid() where id=rid and school_id=sid;
 end if;
 insert into fam_private.comment_moderation_audit(school_id,actor_id,comment_id,report_id,action)
 values(sid,auth.uid(),target,rid,decision);
end;
$$;
create function public.fam_report_comment(cid uuid,why text)
returns void language sql security invoker set search_path='' as $$
 select fam_private.report_comment(cid,why);
$$;
create function public.fam_pending_comment_reports(sid uuid)
returns table(id bigint,comment_id uuid,post_id uuid,reason text,body text)
language sql stable security invoker set search_path='' as $$
 select * from fam_private.pending_comment_reports(sid);
$$;
create function public.fam_act_comment_report(sid uuid,rid bigint,decision text)
returns void language sql security invoker set search_path='' as $$
 select fam_private.act_comment_report(sid,rid,decision);
$$;
revoke all on function fam_private.report_comment(uuid,text),fam_private.pending_comment_reports(uuid),fam_private.act_comment_report(uuid,bigint,text),public.fam_report_comment(uuid,text),public.fam_pending_comment_reports(uuid),public.fam_act_comment_report(uuid,bigint,text) from public,anon,authenticated;
grant execute on function fam_private.report_comment(uuid,text),fam_private.pending_comment_reports(uuid),fam_private.act_comment_report(uuid,bigint,text),public.fam_report_comment(uuid,text),public.fam_pending_comment_reports(uuid),public.fam_act_comment_report(uuid,bigint,text) to authenticated;
commit;
