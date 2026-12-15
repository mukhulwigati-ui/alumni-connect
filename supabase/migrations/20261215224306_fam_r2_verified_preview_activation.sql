-- Preserve a verified Worker preview after the 90-day batch history expires.
-- Activation stays opt-in, and occurs only after a fresh claimed preview.
alter table fam_private.r2_cleanup_settings
  add column if not exists verified_preview_at timestamptz,
  add column if not exists auto_enable_after_preview boolean not null default false;

create or replace function fam_private.refresh_r2_cleanup_proof()
returns void language plpgsql set search_path = '' as $$
declare
  last_preview timestamptz;
begin
  select max(sent_at) into last_preview
    from fam_private.r2_cleanup_batches
    where action = 'preview' and outcome = 'preview'
      and claimed_at is not null and request_id is not null;
  update fam_private.r2_cleanup_settings s
    set verified_preview_at = greatest(s.verified_preview_at, last_preview),
        mode = case when s.mode = 'dry-run' and s.auto_enable_after_preview
          and last_preview >= now() - interval '1 day' then 'live' else s.mode end,
        auto_enable_after_preview = case
          when s.mode <> 'dry-run' or (s.auto_enable_after_preview
            and last_preview >= now() - interval '1 day') then false
          else s.auto_enable_after_preview end
    where s.singleton;
end;
$$;
revoke all on function fam_private.refresh_r2_cleanup_proof() from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION fam_private.dispatch_r2_cleanup()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
  perform fam_private.refresh_r2_cleanup_proof();
  delete from fam_private.r2_cleanup_batches where sent_at < now() - interval '90 days' and outcome is not null;
  delete from fam_private.r2_cleanup_queue where deleted_at < now() - interval '90 days';

  select mode into operation from fam_private.r2_cleanup_settings where singleton;
  if operation is null or operation = 'off' then return; end if;
  select decrypted_secret into endpoint from vault.decrypted_secrets where name = 'fam_r2_cleanup_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'fam_r2_cleanup_secret';
  if coalesce(length(secret), 0) < 32 or
    coalesce(endpoint, '') !~ '^https://[a-z0-9.-]+[.]workers[.]dev/media/internal/cleanup$' then return; end if;
  if operation = 'live' then
    if not exists (select 1 from fam_private.r2_cleanup_settings where singleton and verified_preview_at is not null) then return; end if;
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
$function$
;
-- Seed only from real, retained verified previews; no deletion is performed here.
select fam_private.refresh_r2_cleanup_proof();
