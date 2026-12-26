-- Additive, backward compatible release. Receipts are recorded for new clients;
-- do not enforce a database-wide write block while older Alpha builds remain active.
begin;
create table fam_private.terms_receipts (
  school_id uuid not null,
  user_id uuid not null,
  version text not null check (char_length(version) between 1 and 40),
  accepted_at timestamptz not null default now(),
  primary key (school_id,user_id,version),
  foreign key (school_id,user_id) references public.memberships(school_id,user_id) on delete cascade
);
alter table fam_private.terms_receipts enable row level security;
revoke all on fam_private.terms_receipts from public,anon,authenticated;

create function fam_private.terms_receipt(sid uuid, version_id text, accept_now boolean)
returns boolean language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.is_approved_member(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  -- A stale or fabricated version cannot satisfy the requirement.
  if version_id is distinct from '2026-12-26' or accept_now is null then
    raise exception 'Unknown terms version' using errcode='22023';
  end if;
  if accept_now then
    insert into fam_private.terms_receipts(school_id,user_id,version)
    values(sid,auth.uid(),version_id) on conflict do nothing;
  end if;
  return exists(select 1 from fam_private.terms_receipts r
    where r.school_id=sid and r.user_id=auth.uid() and r.version=version_id);
end;
$$;
create function public.fam_terms_receipt(sid uuid, version_id text, accept_now boolean default false)
returns boolean language sql security invoker set search_path='' as $$
  select fam_private.terms_receipt(sid,version_id,accept_now);
$$;

create table fam_private.profile_reports (
  id bigint generated always as identity primary key,
  school_id uuid not null,
  target_id uuid not null,
  reporter_id uuid not null,
  reason text not null check (char_length(reason) between 8 and 500),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid,
  check(target_id<>reporter_id),
  foreign key(school_id,target_id) references public.memberships(school_id,user_id) on delete cascade,
  foreign key(school_id,reporter_id) references public.memberships(school_id,user_id) on delete cascade
);
alter table fam_private.profile_reports enable row level security;
revoke all on fam_private.profile_reports from public,anon,authenticated;
create unique index profile_reports_one_open on fam_private.profile_reports(school_id,target_id,reporter_id) where resolved_at is null;
create index profile_reports_reporter_recent on fam_private.profile_reports(school_id,reporter_id,created_at desc);
create index profile_reports_open_queue on fam_private.profile_reports(school_id,created_at,id) where resolved_at is null;

create function fam_private.report_profile(sid uuid,target uuid,why text)
returns void language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or target=auth.uid() or not fam_private.is_approved_member(sid)
     or not exists(select 1 from public.memberships m where m.school_id=sid and m.user_id=target and m.status='approved')
     or not fam_private.member_visible(sid,target,true) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  if why is null or char_length(btrim(why)) not between 8 and 500 then
    raise exception 'Invalid report' using errcode='22023';
  end if;
  -- Scope and serialize duplicate/rate checks by the authenticated reporter.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(sid::text || ':' || auth.uid()::text || ':profile_report',0));
  if exists(select 1 from fam_private.profile_reports r where r.school_id=sid
    and r.reporter_id=auth.uid() and r.target_id=target and r.resolved_at is null) then return; end if;
  if (select count(*) from fam_private.profile_reports r where r.school_id=sid and r.reporter_id=auth.uid()
    and r.created_at>now()-interval '24 hours') >= 10
    or exists(select 1 from fam_private.profile_reports r where r.school_id=sid and r.reporter_id=auth.uid()
      and r.target_id=target and r.created_at>now()-interval '24 hours') then
    raise exception 'Profile report rate limited' using errcode='22023';
  end if;
  insert into fam_private.profile_reports(school_id,target_id,reporter_id,reason)
    values(sid,target,auth.uid(),btrim(why)) on conflict do nothing;
end;
$$;

create function fam_private.pending_profile_reports(sid uuid)
returns table(id bigint,target_id uuid,reason text,body text)
language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.can_moderate(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  return query select r.id,r.target_id,r.reason,m.display_name
  from fam_private.profile_reports r join public.memberships m
    on m.school_id=r.school_id and m.user_id=r.target_id
  where r.school_id=sid and r.target_id<>auth.uid() and r.resolved_at is null order by r.created_at,r.id limit 30;
end;
$$;

create function fam_private.resolve_profile_report(sid uuid,rid bigint)
returns void language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.can_moderate(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  update fam_private.profile_reports r set resolved_at=now(),resolved_by=auth.uid()
    where r.school_id=sid and r.id=rid and r.target_id<>auth.uid() and r.resolved_at is null;
  if not found then raise exception 'Report unavailable' using errcode='22023'; end if;
end;
$$;

create function public.fam_report_profile(sid uuid,target uuid,why text)
returns void language sql security invoker set search_path='' as $$
  select fam_private.report_profile(sid,target,why);
$$;
create function public.fam_pending_profile_reports(sid uuid)
returns table(id bigint,target_id uuid,reason text,body text)
language sql stable security invoker set search_path='' as $$
  select * from fam_private.pending_profile_reports(sid);
$$;
create function public.fam_resolve_profile_report(sid uuid,rid bigint)
returns void language sql security invoker set search_path='' as $$
  select fam_private.resolve_profile_report(sid,rid);
$$;

-- Preserve the existing post-report metric and expose a separately labeled,
-- exact actionable profile-report total to the same already-authorized manager.
create or replace function fam_private.management_summary(sid uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text := fam_private.management_role(sid); result jsonb;
begin
  if r is null or r not in ('super_admin','admin','moderator') then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  select jsonb_build_object(
    'open_reports',(select count(*) from public.fam_reports f where f.school_id=sid and f.resolved_at is null),
    'open_profile_reports',(select count(*) from fam_private.profile_reports f
      where f.school_id=sid and f.target_id<>auth.uid() and f.resolved_at is null),
    'my_resolved_7d',(select count(*) from public.fam_reports f where f.school_id=sid
      and f.resolved_by=auth.uid() and f.resolved_at>=now()-interval '7 days')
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
revoke all on function fam_private.management_summary(uuid) from public,anon,authenticated;
grant execute on function fam_private.management_summary(uuid) to authenticated;

-- Counts visible to this viewer only. All reads stay under existing table RLS.
create function public.fam_profile_activity_counts(sid uuid,target uuid)
returns table(posts bigint,replies bigint,reposts bigint)
language sql stable security invoker set search_path='' as $$
  select
    (select count(*) from public.posts p where p.school_id=sid and p.author_id=target and not p.is_repost),
    (select count(*) from public.post_comments c join public.posts p on p.id=c.post_id
      where p.school_id=sid and c.author_id=target),
    (select count(*) from public.posts p where p.school_id=sid and p.author_id=target and p.is_repost)
  from public.memberships m
  where m.school_id=sid and m.user_id=target and m.status='approved'
    and fam_private.is_approved_member(sid);
$$;
revoke all on function fam_private.terms_receipt(uuid,text,boolean),public.fam_terms_receipt(uuid,text,boolean),
  fam_private.report_profile(uuid,uuid,text),fam_private.pending_profile_reports(uuid),fam_private.resolve_profile_report(uuid,bigint),
  public.fam_report_profile(uuid,uuid,text),public.fam_pending_profile_reports(uuid),public.fam_resolve_profile_report(uuid,bigint),
  public.fam_profile_activity_counts(uuid,uuid)
  from public,anon,authenticated;
grant execute on function fam_private.terms_receipt(uuid,text,boolean),public.fam_terms_receipt(uuid,text,boolean),
  fam_private.report_profile(uuid,uuid,text),fam_private.pending_profile_reports(uuid),fam_private.resolve_profile_report(uuid,bigint),
  public.fam_report_profile(uuid,uuid,text),public.fam_pending_profile_reports(uuid),public.fam_resolve_profile_report(uuid,bigint),
  public.fam_profile_activity_counts(uuid,uuid)
  to authenticated;
commit;
