begin;
-- Optional immutable R2 attachments. Previous clients still see and edit text.
alter table public.fam_announcements add column photo_key uuid;
alter table public.alumni_events add column photo_key uuid;
create unique index fam_announcements_photo_key_idx on public.fam_announcements(photo_key) where photo_key is not null;
create unique index alumni_events_photo_key_idx on public.alumni_events(photo_key) where photo_key is not null;

-- Each attempted upload has a server-issued key and a bounded attach window.
-- Leave abandoned/replaced/deleted objects for the authenticated cleanup job.
create table fam_private.bulletin_photo_objects (
  photo_key uuid primary key default gen_random_uuid(),
  entry_kind text not null check(entry_kind in ('announcement','agenda')),
  entry_id uuid not null,
  uploader_id uuid references auth.users on delete set null,
  created_at timestamptz not null default now(),
  attached_at timestamptz,
  eligible_at timestamptz not null default now()+interval '1 hour',
  batch uuid, attempts integer not null default 0, deleted_at timestamptz
);
alter table fam_private.bulletin_photo_objects enable row level security;
revoke all on fam_private.bulletin_photo_objects from public,anon,authenticated;
create index bulletin_photo_objects_ready on fam_private.bulletin_photo_objects(eligible_at) where deleted_at is null;
create index bulletin_photo_objects_uploader on fam_private.bulletin_photo_objects(uploader_id,created_at) where attached_at is null and deleted_at is null;

create function fam_private.reserve_bulletin_photo(kind text, target_id uuid, previous_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare sid uuid; current_key uuid; new_key uuid;
begin
  if auth.uid() is null then return null; end if;
  if kind='announcement' then
    select school_id,photo_key into sid,current_key from public.fam_announcements where id=target_id;
  elsif kind='agenda' then
    select school_id,photo_key into sid,current_key from public.alumni_events where id=target_id;
  else return null; end if;
  if sid is null or not fam_private.fam_is_admin(sid) or current_key is distinct from previous_key then return null; end if;
  -- No unlimited outstanding reservations for a single administrator.
  perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text, 70102));
  if (select count(*) from fam_private.bulletin_photo_objects
      where uploader_id=auth.uid() and attached_at is null and deleted_at is null and created_at>=now()-interval '10 minutes')>=10 then return null; end if;
  insert into fam_private.bulletin_photo_objects(entry_kind,entry_id,uploader_id)
    values(kind,target_id,auth.uid()) returning photo_key into new_key;
  return new_key;
end;
$$;

-- Compare-and-swap prevents concurrent admins from overwriting one another.
-- An old/replaced key cannot be reattached, even during cleanup.
create function fam_private.set_bulletin_photo(kind text, target_id uuid, new_key uuid, previous_key uuid, proof text)
returns boolean language plpgsql security definer set search_path='' as $$
declare saved boolean; secret text;
begin
  if auth.uid() is null or kind not in ('announcement','agenda') or kind is null then return false; end if;
  if new_key is not null then
    -- Only the Worker can attest that it wrote the reserved object.
    select decrypted_secret into secret from vault.decrypted_secrets where name='fam_r2_quota_secret';
    if coalesce(length(secret),0)<32 or proof is null or proof !~ '^[0-9a-f]{64}$' or extensions.hmac(
      convert_to('fam-r2-bulletin-attach-v1'||chr(10)||auth.uid()::text||chr(10)||kind||chr(10)||target_id::text||chr(10)||new_key::text||chr(10)||coalesce(previous_key::text,''),'UTF8'),
      convert_to(secret,'UTF8'),'sha256')<>decode(proof,'hex') then return false; end if;
    perform 1 from fam_private.bulletin_photo_objects o where o.photo_key=new_key
      and o.entry_kind=kind and o.entry_id=target_id and o.uploader_id=auth.uid()
      and o.attached_at is null and o.batch is null and o.deleted_at is null
      and o.created_at>now()-interval '10 minutes' for update;
    if not found then return false; end if;
  end if;
  if kind='announcement' then
    update public.fam_announcements a set photo_key=new_key
    where a.id=target_id and a.photo_key is not distinct from previous_key and fam_private.fam_is_admin(a.school_id);
  else
    update public.alumni_events a set photo_key=new_key
    where a.id=target_id and a.photo_key is not distinct from previous_key and fam_private.fam_is_admin(a.school_id);
  end if;
  saved:=found;
  if saved and new_key is not null then
    update fam_private.bulletin_photo_objects set attached_at=now() where photo_key=new_key;
  end if;
  return saved;
end;
$$;

create function public.fam_reserve_bulletin_photo(kind text,target_id uuid,previous_key uuid)
returns uuid language sql security invoker set search_path='' as $$
  select fam_private.reserve_bulletin_photo(kind,target_id,previous_key);
$$;
create function public.fam_set_bulletin_photo(kind text,target_id uuid,new_key uuid,previous_key uuid,proof text)
returns boolean language sql security invoker set search_path='' as $$
  select fam_private.set_bulletin_photo(kind,target_id,new_key,previous_key,proof);
$$;
revoke all on function fam_private.reserve_bulletin_photo(text,uuid,uuid),public.fam_reserve_bulletin_photo(text,uuid,uuid),
  fam_private.set_bulletin_photo(text,uuid,uuid,uuid,text),public.fam_set_bulletin_photo(text,uuid,uuid,uuid,text) from public,anon,authenticated;
grant execute on function fam_private.reserve_bulletin_photo(text,uuid,uuid),public.fam_reserve_bulletin_photo(text,uuid,uuid),
  fam_private.set_bulletin_photo(text,uuid,uuid,uuid,text),public.fam_set_bulletin_photo(text,uuid,uuid,uuid,text) to authenticated;

-- No direct column write grants. The metadata's key can only be set by the
-- scoped RPC; reads still use existing approved-school-member RLS.
create table fam_private.bulletin_photo_cleanup_batches (
  id uuid primary key default gen_random_uuid(),
  photo_keys uuid[] not null check(cardinality(photo_keys) between 1 and 100),
  sent_at timestamptz not null default now(), claimed_at timestamptz,
  request_id bigint, outcome text check(outcome in ('deleted','retry'))
);
alter table fam_private.bulletin_photo_cleanup_batches enable row level security;
revoke all on fam_private.bulletin_photo_cleanup_batches from public,anon,authenticated;

-- Independent namespace and proof; a bulletin cleanup must never delete a
-- post or comment photo. No new secret, paid resource, or switch is introduced.
create function fam_private.claim_bulletin_photo_cleanup(batch_id uuid, proof text)
returns boolean language plpgsql security definer set search_path='' as $$
declare secret text;
begin
  if batch_id is null or proof is null or proof !~ '^[0-9a-f]{64}$' then return false; end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name='fam_r2_cleanup_secret';
  if coalesce(length(secret),0)<32 or extensions.hmac(
    convert_to('fam-r2-bulletin-claim-v1'||chr(10)||batch_id::text,'UTF8'),
    convert_to(secret,'UTF8'),'sha256')<>decode(proof,'hex') then return false; end if;
  update fam_private.bulletin_photo_cleanup_batches b set claimed_at=now()
  where b.id=batch_id and b.claimed_at is null and b.outcome is null
    and b.sent_at>=now()-interval '5 minutes'
    and (select mode from fam_private.r2_cleanup_settings where singleton)='live'
    and not exists(select 1 from public.fam_announcements a where a.photo_key=any(b.photo_keys))
    and not exists(select 1 from public.alumni_events a where a.photo_key=any(b.photo_keys));
  return found;
end;
$$;
create function public.fam_claim_bulletin_photo_cleanup(batch_id uuid, proof text)
returns boolean language sql security invoker set search_path='' as $$
  select fam_private.claim_bulletin_photo_cleanup(batch_id,proof);
$$;
revoke all on function fam_private.claim_bulletin_photo_cleanup(uuid,text),public.fam_claim_bulletin_photo_cleanup(uuid,text) from public,anon,authenticated;
grant execute on function fam_private.claim_bulletin_photo_cleanup(uuid,text),public.fam_claim_bulletin_photo_cleanup(uuid,text) to anon;

create function fam_private.dispatch_bulletin_photo_cleanup()
returns void language plpgsql set search_path='' as $$
declare endpoint text; secret text; keys uuid[]; batch_id uuid;
  payload text; signed_at text; proof text; http_id bigint;
begin
  if not pg_try_advisory_xact_lock(73482035) then return; end if;
  update fam_private.bulletin_photo_cleanup_batches b set outcome=case
    when b.claimed_at is not null and r.status_code=200 and
      case when pg_input_is_valid(r.content,'jsonb') then
        r.content::jsonb @> jsonb_build_object('batch',b.id,'action','delete','kind','bulletin','count',cardinality(b.photo_keys))
      else false end then 'deleted' else 'retry' end
  from net._http_response r where r.id=b.request_id and b.outcome is null and r.content_type like 'application/json%';
  update fam_private.bulletin_photo_cleanup_batches set outcome='retry' where outcome is null and sent_at<now()-interval '10 minutes';
  update fam_private.bulletin_photo_objects q set deleted_at=case when b.outcome='deleted' then now() else null end,
    eligible_at=now()+least(q.attempts,24)*interval '15 minutes',batch=null
  from fam_private.bulletin_photo_cleanup_batches b where q.batch=b.id and b.outcome is not null;
  delete from fam_private.bulletin_photo_cleanup_batches where sent_at<now()-interval '90 days' and outcome is not null;
  delete from fam_private.bulletin_photo_objects where deleted_at<now()-interval '90 days';
  if (select mode from fam_private.r2_cleanup_settings where singleton) is distinct from 'live' then return; end if;
  select decrypted_secret into endpoint from vault.decrypted_secrets where name='fam_r2_cleanup_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name='fam_r2_cleanup_secret';
  if coalesce(length(secret),0)<32 or coalesce(endpoint,'') !~ '^https://[a-z0-9.-]+[.]workers[.]dev/media/internal/cleanup$' then return; end if;
  select array_agg(q.photo_key order by q.photo_key) into keys from (
    select o.photo_key from fam_private.bulletin_photo_objects o
    where o.deleted_at is null and o.batch is null and o.eligible_at<=now()
    and not exists(select 1 from public.fam_announcements a where a.photo_key=o.photo_key)
    and not exists(select 1 from public.alumni_events a where a.photo_key=o.photo_key)
    order by eligible_at,photo_key limit 100
  ) q;
  if keys is null then return; end if;
  insert into fam_private.bulletin_photo_cleanup_batches(photo_keys) values(keys) returning id into batch_id;
  update fam_private.bulletin_photo_objects set batch=batch_id,attempts=attempts+1 where photo_key=any(keys);
  payload:=jsonb_build_object('batch',batch_id,'ids',keys,'action','delete','kind','bulletin')::text;
  signed_at:=floor(extract(epoch from clock_timestamp()))::bigint::text;
  proof:=encode(extensions.hmac(convert_to('fam-r2-cleanup-v2'||chr(10)||signed_at||chr(10)||payload,'UTF8'),
    convert_to(secret,'UTF8'),'sha256'),'hex');
  http_id:=net.http_post(url:=endpoint,headers:=jsonb_build_object('Content-Type','application/json',
    'X-FAM-Timestamp',signed_at,'X-FAM-Signature',proof),body:=jsonb_build_object('payload',payload),timeout_milliseconds:=20000);
  update fam_private.bulletin_photo_cleanup_batches set request_id=http_id where id=batch_id;
end;
$$;
revoke all on function fam_private.dispatch_bulletin_photo_cleanup() from public,anon,authenticated;
do $$ begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('fam-bulletin-photo-cleanup','9,24,39,54 * * * *','select fam_private.dispatch_bulletin_photo_cleanup()');
  end if;
end; $$;
notify pgrst,'reload schema';
commit;
