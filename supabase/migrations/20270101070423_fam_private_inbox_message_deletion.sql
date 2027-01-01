-- Per-participant deletion plus sender-only withdrawal. No bulk changes to messages.
begin;
alter table fam_private.direct_messages
  add column sender_hidden_at timestamptz,
  add column recipient_hidden_at timestamptz,
  add column deleted_for_all_at timestamptz;

-- No table privileges are added. Existing reports retain only their already
-- selected evidence; non-reported messages are redacted on withdrawal.
create function fam_private.dm_delete(sid uuid, peer uuid, mid bigint, for_all boolean)
returns void language plpgsql security definer set search_path='' as $$
declare msg fam_private.direct_messages%rowtype;
begin
  if for_all is null or not fam_private.dm_peer_visible(sid,peer,false) then
    raise exception 'Pesan tidak tersedia' using errcode='42501';
  end if;
  select * into msg from fam_private.direct_messages m
    where m.id=mid and m.school_id=sid
      and ((m.sender_id=auth.uid() and m.recipient_id=peer)
        or (m.recipient_id=auth.uid() and m.sender_id=peer))
    for update;
  if not found or (for_all and msg.sender_id<>auth.uid()) then
    raise exception 'Pesan tidak tersedia' using errcode='42501';
  end if;
  if for_all then
    update fam_private.direct_messages m set deleted_for_all_at=now(),
      body=case when exists(select 1 from fam_private.direct_message_reports r where r.message_id=m.id)
        then m.body else 'Pesan telah dihapus' end
      where m.id=msg.id and m.deleted_for_all_at is null;
  elsif msg.sender_id=auth.uid() then
    update fam_private.direct_messages set sender_hidden_at=now()
      where id=msg.id and sender_hidden_at is null;
  else
    update fam_private.direct_messages set recipient_hidden_at=now()
      where id=msg.id and recipient_hidden_at is null;
  end if;
end;
$$;

-- Reconcile older messages already loaded in the room without refetching their
-- contents. A bounded list and participant check avoid unbounded cache/polling.
create function fam_private.dm_removed(sid uuid, peer uuid, mids bigint[])
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if not fam_private.dm_peer_visible(sid,peer,false) then
    raise exception 'Pesan tidak tersedia' using errcode='42501';
  end if;
  if mids is null or cardinality(mids)>500 then
    raise exception 'Invalid message ids' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(v)),'[]'::jsonb) into result
    from (select m.id, case when m.sender_id=auth.uid()
         then m.sender_hidden_at is not null else m.recipient_hidden_at is not null end as hidden,
         m.deleted_for_all_at is not null as deleted_for_all
      from fam_private.direct_messages m where m.id=any(mids) and m.school_id=sid
      and ((m.sender_id=auth.uid() and m.recipient_id=peer)
        or (m.recipient_id=auth.uid() and m.sender_id=peer))
      and (m.deleted_for_all_at is not null
        or (m.sender_id=auth.uid() and m.sender_hidden_at is not null)
        or (m.recipient_id=auth.uid() and m.recipient_hidden_at is not null))) v;
  return result;
end;
$$;

create or replace function fam_private.dm_threads(sid uuid, page_offset integer)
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
    select m.id,m.created_at,m.recipient_id,m.read_at,m.deleted_for_all_at,
      case when m.sender_id=auth.uid() then m.recipient_id else m.sender_id end as peer
    from fam_private.direct_messages m
    where m.school_id=sid and
      ((m.sender_id=auth.uid() and m.sender_hidden_at is null)
        or (m.recipient_id=auth.uid() and m.recipient_hidden_at is null))
  ), threads as (
    select r.peer, max(r.id) as latest_id, max(r.created_at) as latest_at,
      count(*) filter(where r.recipient_id=auth.uid() and r.read_at is null and r.deleted_for_all_at is null) as unread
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

create or replace function fam_private.dm_unread(sid uuid)
returns bigint language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.is_approved_member(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  return (select count(*) from fam_private.direct_messages m
    where m.school_id=sid and m.recipient_id=auth.uid() and m.read_at is null and m.recipient_hidden_at is null and m.deleted_for_all_at is null
      and fam_private.dm_peer_visible(sid,m.sender_id,false));
end;
$$;

create or replace function fam_private.dm_read(sid uuid, peer uuid, before_id bigint)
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
  from (select m.id,m.sender_id,
      case when m.deleted_for_all_at is not null then 'Pesan telah dihapus' else m.body end as body,
      m.created_at,m.deleted_for_all_at is not null as deleted_for_all
    from fam_private.direct_messages m where m.school_id=sid
      and ((m.sender_id=auth.uid() and m.recipient_id=peer and m.sender_hidden_at is null)
        or (m.recipient_id=auth.uid() and m.sender_id=peer and m.recipient_hidden_at is null))
      and (before_id is null or m.id<before_id)
    order by m.id desc limit 50) v;
  return result;
end;
$$;

create or replace function fam_private.dm_report(sid uuid, mid bigint, why text)
returns void language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or not fam_private.is_approved_member(sid)
 then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  -- Serialize with deletion so already-reported evidence is not accidentally lost.
  perform 1 from fam_private.direct_messages m
    where m.id=mid and m.school_id=sid and m.recipient_id=auth.uid()
      and m.deleted_for_all_at is null and m.recipient_hidden_at is null
    for update;
  if not found then raise exception 'Forbidden' using errcode='42501'; end if;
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
create function public.fam_dm_delete(sid uuid,peer uuid,mid bigint,for_all boolean)
returns void language sql security invoker set search_path='' as $$select fam_private.dm_delete(sid,peer,mid,for_all);$$;
create function public.fam_dm_removed(sid uuid,peer uuid,mids bigint[])
returns jsonb language sql stable security invoker set search_path='' as $$select fam_private.dm_removed(sid,peer,mids);$$;
revoke all on function fam_private.dm_delete(uuid,uuid,bigint,boolean),fam_private.dm_removed(uuid,uuid,bigint[]),
  public.fam_dm_delete(uuid,uuid,bigint,boolean),public.fam_dm_removed(uuid,uuid,bigint[]) from public,anon,authenticated;
grant execute on function fam_private.dm_delete(uuid,uuid,bigint,boolean),fam_private.dm_removed(uuid,uuid,bigint[]),
  public.fam_dm_delete(uuid,uuid,bigint,boolean),public.fam_dm_removed(uuid,uuid,bigint[]) to authenticated;
commit;
