begin;
create table if not exists fam_private.r2_retention_candidates (
  post_id uuid primary key references public.posts(id) on delete cascade,
  discovered_at timestamptz not null default now()
);
create table fam_private.r2_cleanup_queue (
  post_id uuid primary key,
  eligible_at timestamptz not null default now() + interval '1 hour',
  attempts integer not null default 0,
  batch uuid,
  deleted_at timestamptz
);
create index r2_cleanup_queue_ready_idx on fam_private.r2_cleanup_queue(eligible_at) where deleted_at is null;
create table fam_private.r2_cleanup_batches (
  id uuid primary key default gen_random_uuid(),
  sent_at timestamptz not null default now(),
  claimed_at timestamptz,
  action text not null check (action in ('preview','delete')),
  post_ids uuid[] not null check (cardinality(post_ids) between 1 and 100),
  request_id bigint,
  outcome text check (outcome in ('preview','deleted','retry'))
);
create table fam_private.r2_cleanup_settings (
  singleton boolean primary key default true check (singleton),
  mode text not null default 'dry-run' check (mode in ('off','dry-run','live'))
);
insert into fam_private.r2_cleanup_settings(singleton) values(true);
alter table fam_private.r2_retention_candidates enable row level security;
alter table fam_private.r2_cleanup_queue enable row level security;
alter table fam_private.r2_cleanup_batches enable row level security;
alter table fam_private.r2_cleanup_settings enable row level security;
revoke all on fam_private.r2_retention_candidates, fam_private.r2_cleanup_queue,
  fam_private.r2_cleanup_batches, fam_private.r2_cleanup_settings from public, anon, authenticated;

create function fam_private.r2_retention_eligible(pid uuid, body text, created timestamptz)
returns boolean language plpgsql stable set search_path = '' as $$
declare legacy_media boolean;
begin
  if created >= now() - (case when body like '[UMKM FAM]%' then interval '60 days' else interval '30 days' end)
    or exists (select 1 from public.fam_reports r where r.post_id = pid and r.resolved_at is null) then
    return false;
  end if;
  if to_regclass('public.post_media') is not null then
    execute 'select exists(select 1 from public.post_media where post_id = $1)' into legacy_media using pid;
    return not legacy_media;
  end if;
  return true;
end;
$$;
revoke all on function fam_private.r2_retention_eligible(uuid,text,timestamptz) from public, anon, authenticated;

create or replace function fam_private.scan_r2_retention()
returns integer language plpgsql set search_path = '' as $$
declare n integer;
begin
  if not pg_try_advisory_xact_lock(73482032) then return 0; end if;
  delete from fam_private.r2_retention_candidates q using public.posts p
    where q.post_id = p.id and (not p.photo_attached
      or not fam_private.r2_retention_eligible(p.id, p.body, p.created_at));
  insert into fam_private.r2_retention_candidates(post_id)
  select p.id from public.posts p where p.photo_attached and not p.is_repost
    and p.created_at < now() - interval '30 days'
    and fam_private.r2_retention_eligible(p.id, p.body, p.created_at)
    and not exists(select 1 from fam_private.r2_retention_candidates q where q.post_id = p.id)
  order by p.created_at, p.id limit 100 on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke all on function fam_private.scan_r2_retention() from public, anon, authenticated;

-- The FK from reports locks the post. Recheck protection after acquiring the conflicting row lock.
create function fam_private.retire_r2_posts()
returns integer language plpgsql set search_path = '' as $$
declare candidate public.posts%rowtype; removed integer := 0;
begin
  if (select mode from fam_private.r2_cleanup_settings where singleton) is distinct from 'live' then
    return 0;
  end if;
  for candidate in
    select p.* from fam_private.r2_retention_candidates q join public.posts p on p.id = q.post_id
    where q.discovered_at < now() - interval '1 day'
    order by q.discovered_at, p.id limit 100 for update of p skip locked
  loop
    if candidate.photo_attached and not candidate.is_repost
      and fam_private.r2_retention_eligible(candidate.id, candidate.body, candidate.created_at) then
      delete from public.posts where id = candidate.id;
      removed := removed + 1;
    end if;
  end loop;
  return removed;
end;
$$;
revoke all on function fam_private.retire_r2_posts() from public, anon, authenticated;

-- Queue a possible object even if the Worker was interrupted before attaching it.
-- The delay allows an in-flight upload that already passed authorization to settle.
create function fam_private.queue_r2_post_removal()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not old.is_repost then
    insert into fam_private.r2_cleanup_queue(post_id) values(old.id) on conflict do nothing;
  end if;
  return old;
end;
$$;
revoke all on function fam_private.queue_r2_post_removal() from public, anon, authenticated;
create trigger fam_queue_post_photo after delete on public.posts
  for each row execute function fam_private.queue_r2_post_removal();

-- The endpoint is authenticated with a separate proof for each DB-generated batch.
-- No client role can enumerate candidates, read the key, or claim a batch twice.
create function public.fam_claim_r2_cleanup(batch_id uuid, proof text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare secret text;
begin
  if batch_id is null or proof is null or proof !~ '^[0-9a-f]{64}$' then return false; end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'fam_r2_cleanup_secret';
  if coalesce(length(secret), 0) < 32 or extensions.hmac(
    convert_to('fam-r2-claim-v2' || chr(10) || batch_id::text, 'UTF8'),
    convert_to(secret, 'UTF8'), 'sha256') <> decode(proof, 'hex') then return false; end if;
  update fam_private.r2_cleanup_batches b set claimed_at = now()
  where b.id = batch_id and b.claimed_at is null and b.outcome is null
    and b.sent_at >= now() - interval '5 minutes'
    and (select mode from fam_private.r2_cleanup_settings where singleton) =
      case when b.action = 'delete' then 'live' else 'dry-run' end
    and (b.action = 'preview' or not exists (select 1 from public.posts p where p.id = any(b.post_ids)));
  return found;
end;
$$;
revoke all on function public.fam_claim_r2_cleanup(uuid,text) from public, anon, authenticated;
grant execute on function public.fam_claim_r2_cleanup(uuid,text) to anon;

create function fam_private.dispatch_r2_cleanup()
returns void language plpgsql set search_path = '' as $$
declare
  endpoint text; secret text; operation text; post_ids uuid[]; batch_id uuid;
  payload text; signed_at text; proof text; http_id bigint;
begin
  if not pg_try_advisory_xact_lock(73482033) then return; end if;

  -- pg_net responses are ephemeral. A missing or invalid response reschedules the durable queue.
  update fam_private.r2_cleanup_batches b set outcome = case
    when b.claimed_at is not null and r.status_code = 200 and
      case when pg_input_is_valid(r.content, 'jsonb') then
        r.content::jsonb @> jsonb_build_object('batch', b.id, 'action', b.action, 'count', cardinality(b.post_ids))
      else false end
      then case when b.action = 'delete' then 'deleted' else 'preview' end
    else 'retry' end
  from net._http_response r where r.id = b.request_id and b.outcome is null
    and r.content_type like 'application/json%';
  update fam_private.r2_cleanup_batches set outcome = 'retry'
    where outcome is null and sent_at < now() - interval '10 minutes';
  update fam_private.r2_cleanup_queue q set
    deleted_at = case when b.outcome = 'deleted' then now() else null end,
    eligible_at = now() + least(q.attempts, 24) * interval '15 minutes', batch = null
  from fam_private.r2_cleanup_batches b where q.batch = b.id and b.outcome is not null;
  delete from fam_private.r2_cleanup_batches where sent_at < now() - interval '90 days' and outcome is not null;
  delete from fam_private.r2_cleanup_queue where deleted_at < now() - interval '90 days';

  select mode into operation from fam_private.r2_cleanup_settings where singleton;
  if operation is null or operation = 'off' then return; end if;
  select decrypted_secret into endpoint from vault.decrypted_secrets where name = 'fam_r2_cleanup_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'fam_r2_cleanup_secret';
  if coalesce(length(secret), 0) < 32 or
    coalesce(endpoint, '') !~ '^https://[a-z0-9.-]+[.]workers[.]dev/media/internal/cleanup$' then return; end if;
  if operation = 'live' then
    if not exists (select 1 from fam_private.r2_cleanup_batches where outcome = 'preview') then return; end if;
    perform fam_private.retire_r2_posts();
    operation := 'delete';
    select array_agg(q.post_id order by q.post_id) into post_ids from (
      select post_id from fam_private.r2_cleanup_queue
      where deleted_at is null and batch is null and eligible_at <= now()
      order by eligible_at, post_id limit 100
    ) q;
  else
    operation := 'preview';
    if exists (select 1 from fam_private.r2_cleanup_batches where action = 'preview'
      and sent_at > now() - interval '1 day' and (outcome is null or outcome = 'preview')) then return; end if;
    select array_agg(q.post_id order by q.post_id) into post_ids from (
      select post_id from fam_private.r2_retention_candidates order by discovered_at, post_id limit 100
    ) q;
  end if;
  if post_ids is null then return; end if;

  insert into fam_private.r2_cleanup_batches(action, post_ids) values(operation, post_ids) returning id into batch_id;
  if operation = 'delete' then
    update fam_private.r2_cleanup_queue set batch = batch_id, attempts = attempts + 1
      where post_id = any(post_ids);
  end if;
  payload := jsonb_build_object('batch', batch_id, 'ids', post_ids, 'action', operation)::text;
  signed_at := floor(extract(epoch from clock_timestamp()))::bigint::text;
  proof := encode(extensions.hmac(convert_to('fam-r2-cleanup-v2' || chr(10) || signed_at || chr(10) || payload, 'UTF8'),
    convert_to(secret, 'UTF8'), 'sha256'), 'hex');
  http_id := net.http_post(url := endpoint, headers := jsonb_build_object('Content-Type', 'application/json',
    'X-FAM-Timestamp', signed_at, 'X-FAM-Signature', proof),
    body := jsonb_build_object('payload', payload), timeout_milliseconds := 20000);
  update fam_private.r2_cleanup_batches set request_id = http_id where id = batch_id;
end;
$$;
revoke all on function fam_private.dispatch_r2_cleanup() from public, anon, authenticated;

do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('fam-r2-retention-scan','10 20 * * *','select fam_private.scan_r2_retention()');
    perform cron.schedule('fam-r2-cleanup-dispatch','*/15 * * * *','select fam_private.dispatch_r2_cleanup()');
  end if;
end;
$$;
commit;
