-- Draft: narrowly scoped moderation for reported posts, after RBAC foundation.
begin;
create function fam_private.can_moderate(sid uuid)
returns boolean language sql stable security invoker set search_path='' as $$
 select coalesce(fam_private.management_role(sid) in ('super_admin','admin','moderator'),false);
$$;
revoke all on function fam_private.can_moderate(uuid) from public,anon,authenticated;
grant execute on function fam_private.can_moderate(uuid) to authenticated;
create or replace function fam_private.fam_reports_pending(sid uuid)
returns table(id bigint,post_id uuid,reason text,body text)
language plpgsql security definer set search_path='' as $$
begin
 if not fam_private.can_moderate(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 return query select r.id,r.post_id,r.reason,p.body from public.fam_reports r
 join public.posts p on p.id=r.post_id and p.school_id=r.school_id
 where r.school_id=sid and r.resolved_at is null order by r.created_at,r.id limit 30;
end;
$$;
create or replace function fam_private.fam_resolve_report(sid uuid,rid bigint)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not fam_private.can_moderate(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 update public.fam_reports set resolved_at=now(),resolved_by=auth.uid()
 where school_id=sid and id=rid and resolved_at is null;
end;
$$;
-- Moderators may remove only posts with an open report in their own community.
-- Retain a minimal audit trail independent of deletion cascades.
create table fam_private.moderation_removals (
 id bigint generated always as identity primary key,
 school_id uuid not null, actor_id uuid not null, post_id uuid not null,
 report_id bigint not null, removed_at timestamptz not null default now()
);
alter table fam_private.moderation_removals enable row level security;
revoke all on fam_private.moderation_removals from public,anon,authenticated;
create function fam_private.remove_reported_post(sid uuid,rid bigint)
returns void language plpgsql security definer set search_path='' as $$
declare target uuid;
begin
 if not fam_private.can_moderate(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 select r.post_id into target from public.fam_reports r
 where r.school_id=sid and r.id=rid and r.resolved_at is null for update;
 if not found then raise exception 'Report unavailable' using errcode='22023'; end if;
 delete from public.posts p where p.school_id=sid and p.id=target;
 if not found then raise exception 'Post unavailable' using errcode='22023'; end if;
 insert into fam_private.moderation_removals(school_id,actor_id,post_id,report_id)
 values(sid,auth.uid(),target,rid);
end;
$$;
create function public.fam_remove_reported_post(sid uuid,rid bigint)
returns void language sql security invoker set search_path='' as $$
 select fam_private.remove_reported_post(sid,rid);
$$;
revoke all on function fam_private.remove_reported_post(uuid,bigint),public.fam_remove_reported_post(uuid,bigint) from public,anon,authenticated;
grant execute on function fam_private.remove_reported_post(uuid,bigint),public.fam_remove_reported_post(uuid,bigint) to authenticated;
commit;
