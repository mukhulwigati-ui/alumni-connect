-- Private text-only correspondence. No public table, media, or general admin access.
begin;
create table fam_private.direct_messages (
  id bigint generated always as identity primary key,
  school_id uuid not null,
  sender_id uuid not null,
  recipient_id uuid not null,
  body text not null check (pg_catalog.char_length(pg_catalog.btrim(body)) between 1 and 2000
    and body ~ '[^[:space:]]' and body !~* 'data:(image|video|audio)/'),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  check (sender_id <> recipient_id),
  foreign key(school_id,sender_id) references public.memberships(school_id,user_id) on delete cascade,
  foreign key(school_id,recipient_id) references public.memberships(school_id,user_id) on delete cascade
);
alter table fam_private.direct_messages enable row level security;
revoke all on fam_private.direct_messages from public,anon,authenticated;
create index direct_messages_sender_peer on fam_private.direct_messages(school_id,sender_id,recipient_id,id desc);
create index direct_messages_recipient_peer on fam_private.direct_messages(school_id,recipient_id,sender_id,id desc);
create index direct_messages_sender_rate on fam_private.direct_messages(school_id,sender_id,created_at desc);
create index direct_messages_unread on fam_private.direct_messages(school_id,recipient_id,sender_id) where read_at is null;

create table fam_private.direct_message_reports (
  id bigint generated always as identity primary key,
  message_id bigint not null unique references fam_private.direct_messages(id) on delete cascade,
  reason text not null check (pg_catalog.char_length(reason) between 8 and 500),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references auth.users(id) on delete set null
);
alter table fam_private.direct_message_reports enable row level security;
revoke all on fam_private.direct_message_reports from public,anon,authenticated;
create index direct_message_reports_open on fam_private.direct_message_reports(created_at,id) where resolved_at is null;

-- Derive the viewer from the verified session, not client-supplied metadata.
-- A block by either party hides the thread. Mute hides it for the person
-- muting; sending to or from a muted peer is also unavailable.
create function fam_private.dm_peer_visible(sid uuid, peer uuid, sending boolean)
returns boolean language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and peer is not null and peer <> auth.uid()
    and fam_private.is_approved_member(sid)
    and exists(select 1 from public.memberships m
      where m.school_id=sid and m.user_id=peer and m.status='approved')
    and fam_private.member_visible(sid,peer,true)
    and (not sending or fam_private.visible_between(sid,peer,auth.uid(),true));
$$;
revoke all on function fam_private.dm_peer_visible(uuid,uuid,boolean) from public,anon,authenticated;

create function fam_private.dm_send(sid uuid, peer uuid, message_text text)
returns bigint language plpgsql security definer set search_path='' as $$
declare result bigint;
begin
  if not fam_private.dm_peer_visible(sid,peer,true)
      or not fam_private.terms_receipt(sid,'2026-12-26',false) then
    raise exception 'Pesan tidak tersedia' using errcode='42501';
  end if;
  if message_text is null or char_length(btrim(message_text)) not between 1 and 2000
      or message_text !~ '[^[:space:]]' or message_text ~* 'data:(image|video|audio)/' then
    raise exception 'Pesan harus berupa teks' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(sid::text || ':' || auth.uid()::text || ':dm',0));
  if (select count(*) from fam_private.direct_messages m where m.school_id=sid and m.sender_id=auth.uid()
      and m.created_at > now()-interval '1 minute') >= 20
    or (select count(*) from fam_private.direct_messages m where m.school_id=sid and m.sender_id=auth.uid()
      and m.created_at > now()-interval '24 hours') >= 200 then
    raise exception 'Too many messages' using errcode='22023';
  end if;
  insert into fam_private.direct_messages(school_id,sender_id,recipient_id,body)
    values(sid,auth.uid(),peer,btrim(message_text)) returning id into result;
  return result;
end;
$$;

create function fam_private.dm_threads(sid uuid, page_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if auth.uid() is null or not fam_private.is_approved_member(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  if page_offset is null or page_offset < 0 or page_offset > 100000 then
    raise exception 'Invalid page' using errcode='22023';
  end if;
  with relevant as (
    select m.id,m.created_at,m.recipient_id,m.read_at,
      case when m.sender_id=auth.uid() then m.recipient_id else m.sender_id end as peer
    from fam_private.direct_messages m
    where m.school_id=sid and (m.sender_id=auth.uid() or m.recipient_id=auth.uid())
  ), threads as (
    select r.peer, max(r.id) as latest_id, max(r.created_at) as latest_at,
      count(*) filter(where r.recipient_id=auth.uid() and r.read_at is null) as unread
    from relevant r group by r.peer
  ), visible as (
    select t.peer,m.display_name,t.latest_id,t.latest_at,t.unread
    from threads t join public.memberships m on m.school_id=sid and m.user_id=t.peer
    where fam_private.dm_peer_visible(sid,t.peer,false)
    order by t.latest_id desc limit 50 offset page_offset
  )
  select coalesce(jsonb_agg(to_jsonb(v) order by v.latest_id desc),'[]'::jsonb)
  into result from visible v;
  return result;
end;
$$;

create function fam_private.dm_unread(sid uuid)
returns bigint language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.is_approved_member(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  return (select count(*) from fam_private.direct_messages m
    where m.school_id=sid and m.recipient_id=auth.uid() and m.read_at is null
      and fam_private.dm_peer_visible(sid,m.sender_id,false));
end;
$$;

create function fam_private.dm_read(sid uuid, peer uuid, before_id bigint)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if not fam_private.dm_peer_visible(sid,peer,false) then
    raise exception 'Pesan tidak tersedia' using errcode='42501';
  end if;
  if before_id is not null and before_id < 1 then
    raise exception 'Invalid page' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(v) order by v.id desc),'[]'::jsonb) into result
  from (select m.id,m.sender_id,m.body,m.created_at
    from fam_private.direct_messages m where m.school_id=sid
      and ((m.sender_id=auth.uid() and m.recipient_id=peer)
        or (m.recipient_id=auth.uid() and m.sender_id=peer))
      and (before_id is null or m.id<before_id)
    order by m.id desc limit 50) v;
  return result;
end;
$$;

create function fam_private.dm_mark_read(sid uuid, peer uuid, through_id bigint)
returns void language plpgsql security definer set search_path='' as $$
begin
  if not fam_private.dm_peer_visible(sid,peer,false) then
    raise exception 'Pesan tidak tersedia' using errcode='42501';
  end if;
  if through_id is null or through_id < 1 or not exists(select 1 from fam_private.direct_messages m
      where m.school_id=sid and m.sender_id=peer and m.recipient_id=auth.uid() and m.id=through_id) then
    raise exception 'Invalid message' using errcode='22023';
  end if;
  update fam_private.direct_messages m set read_at=now()
    where m.school_id=sid and m.sender_id=peer and m.recipient_id=auth.uid()
      and m.id<=through_id and m.read_at is null;
end;
$$;

-- Report only a single selected incoming message; never disclose a complete
-- conversation. Reporting remains possible via RPC after blocking the sender.
create function fam_private.dm_report(sid uuid, mid bigint, why text)
returns void language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.is_approved_member(sid)
    or not exists(select 1 from fam_private.direct_messages m
      where m.id=mid and m.school_id=sid and m.recipient_id=auth.uid()) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  if why is null or char_length(btrim(why)) not between 8 and 500 then
    raise exception 'Invalid report' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(sid::text || ':' || auth.uid()::text || ':dm_report',0));
  if exists(select 1 from fam_private.direct_message_reports r where r.message_id=mid) then return; end if;
  if (select count(*) from fam_private.direct_message_reports r
      join fam_private.direct_messages m on m.id=r.message_id
      where m.school_id=sid and m.recipient_id=auth.uid() and r.created_at>now()-interval '24 hours') >= 10 then
    raise exception 'Report rate limited' using errcode='22023';
  end if;
  insert into fam_private.direct_message_reports(message_id,reason) values(mid,btrim(why))
    on conflict do nothing;
end;
$$;

create function fam_private.dm_reports_pending(sid uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if auth.uid() is null or not fam_private.can_moderate(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  select coalesce(jsonb_agg(to_jsonb(v) order by v.id),'[]'::jsonb) into result
  from (select r.id,r.reason,m.sender_id as target_id,m.body
    from fam_private.direct_message_reports r join fam_private.direct_messages m on m.id=r.message_id
    where m.school_id=sid and m.sender_id<>auth.uid() and m.recipient_id<>auth.uid() and r.resolved_at is null
    order by r.id limit 30) v;
  return result;
end;
$$;

create function fam_private.dm_resolve_report(sid uuid, rid bigint)
returns void language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.can_moderate(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  update fam_private.direct_message_reports r set resolved_at=now(),resolved_by=auth.uid()
    from fam_private.direct_messages m where m.id=r.message_id
      and m.school_id=sid and m.sender_id<>auth.uid() and m.recipient_id<>auth.uid()
      and r.id=rid and r.resolved_at is null;
  if not found then raise exception 'Report unavailable' using errcode='22023'; end if;
end;
$$;

-- Preserve existing role-scoped summary fields; message-report total excludes
-- either participant, exactly matching the moderation queue.
create or replace function fam_private.management_summary(sid uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $dm_summary$
declare r text := fam_private.management_role(sid); result jsonb;
begin
  if r is null or r not in ('super_admin','admin','moderator') then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  select jsonb_build_object(
    'open_reports',(select count(*) from public.fam_reports f where f.school_id=sid and f.resolved_at is null),
    'open_profile_reports',(select count(*) from fam_private.profile_reports f
      where f.school_id=sid and f.target_id<>auth.uid() and f.resolved_at is null),
    'open_message_reports',(select count(*) from fam_private.direct_message_reports r
      join fam_private.direct_messages m on m.id=r.message_id
      where m.school_id=sid and m.sender_id<>auth.uid() and m.recipient_id<>auth.uid() and r.resolved_at is null),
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
$dm_summary$;
revoke all on function fam_private.management_summary(uuid) from public,anon,authenticated;
grant execute on function fam_private.management_summary(uuid) to authenticated;

-- Public Data API wrappers have no privileges of their own.
create function public.fam_dm_send(sid uuid, peer uuid, message_text text) returns bigint
language sql security invoker set search_path='' as $$select fam_private.dm_send(sid,peer,message_text);$$;
create function public.fam_dm_threads(sid uuid,page_offset integer default 0) returns jsonb
language sql stable security invoker set search_path='' as $$select fam_private.dm_threads(sid,page_offset);$$;
create function public.fam_dm_unread(sid uuid) returns bigint
language sql stable security invoker set search_path='' as $$select fam_private.dm_unread(sid);$$;
create function public.fam_dm_read(sid uuid,peer uuid,before_id bigint default null) returns jsonb
language sql stable security invoker set search_path='' as $$select fam_private.dm_read(sid,peer,before_id);$$;
create function public.fam_dm_mark_read(sid uuid,peer uuid,through_id bigint) returns void
language sql security invoker set search_path='' as $$select fam_private.dm_mark_read(sid,peer,through_id);$$;
create function public.fam_dm_report(sid uuid,mid bigint,why text) returns void
language sql security invoker set search_path='' as $$select fam_private.dm_report(sid,mid,why);$$;
create function public.fam_dm_reports_pending(sid uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select fam_private.dm_reports_pending(sid);$$;
create function public.fam_dm_resolve_report(sid uuid,rid bigint) returns void
language sql security invoker set search_path='' as $$select fam_private.dm_resolve_report(sid,rid);$$;

revoke all on function fam_private.dm_send(uuid,uuid,text),fam_private.dm_threads(uuid,integer),
  fam_private.dm_unread(uuid),fam_private.dm_read(uuid,uuid,bigint),fam_private.dm_mark_read(uuid,uuid,bigint),
  fam_private.dm_report(uuid,bigint,text),fam_private.dm_reports_pending(uuid),fam_private.dm_resolve_report(uuid,bigint),
  public.fam_dm_send(uuid,uuid,text),public.fam_dm_threads(uuid,integer),public.fam_dm_unread(uuid),
  public.fam_dm_read(uuid,uuid,bigint),public.fam_dm_mark_read(uuid,uuid,bigint),public.fam_dm_report(uuid,bigint,text),
  public.fam_dm_reports_pending(uuid),public.fam_dm_resolve_report(uuid,bigint)
  from public,anon,authenticated;
grant execute on function fam_private.dm_send(uuid,uuid,text),fam_private.dm_threads(uuid,integer),
  fam_private.dm_unread(uuid),fam_private.dm_read(uuid,uuid,bigint),fam_private.dm_mark_read(uuid,uuid,bigint),
  fam_private.dm_report(uuid,bigint,text),fam_private.dm_reports_pending(uuid),fam_private.dm_resolve_report(uuid,bigint),
  public.fam_dm_send(uuid,uuid,text),public.fam_dm_threads(uuid,integer),public.fam_dm_unread(uuid),
  public.fam_dm_read(uuid,uuid,bigint),public.fam_dm_mark_read(uuid,uuid,bigint),public.fam_dm_report(uuid,bigint,text),
  public.fam_dm_reports_pending(uuid),public.fam_dm_resolve_report(uuid,bigint)
  to authenticated;
commit;
