begin;
-- Preserve production's manual override without depending on archived migrations in staging.
create table if not exists fam_private.quota_guard (
  singleton boolean primary key default true check (singleton),
  manual_mode integer not null default 0 check (manual_mode between 0 and 4),
  database_mode integer not null default 0 check (database_mode between 0 and 4),
  database_bytes bigint not null default 0,
  checked_at timestamptz not null default now()
);
insert into fam_private.quota_guard(singleton) values (true) on conflict do nothing;
alter table fam_private.quota_guard enable row level security;
drop policy if exists quota_guard_read on fam_private.quota_guard;
revoke all on fam_private.quota_guard from public, anon, authenticated;
revoke select (singleton, manual_mode, database_mode, database_bytes, checked_at)
  on fam_private.quota_guard from anon, authenticated;

create table fam_private.quota_metrics (
  metric text primary key,
  ceiling bigint check (ceiling > 0),
  cadence text not null check (cadence in ('capacity', 'day', 'month', 'minute')),
  max_age interval not null,
  scope text not null check (scope in ('database', 'storage', 'egress', 'media_read', 'media_write', 'advisory')),
  used bigint check (used >= 0),
  reserved_total bigint check (reserved_total >= 0),
  last_reservation_at timestamptz,
  observed_at timestamptz,
  reset_at timestamptz,
  source text check (source in ('provider', 'database', 'estimate')),
  mode integer not null default 0 check (mode between 0 and 4),
  check (cadence = 'capacity' or used is null or reset_at > observed_at)
);
alter table fam_private.quota_metrics enable row level security;
revoke all on fam_private.quota_metrics from public, anon, authenticated;

insert into fam_private.quota_metrics(metric, ceiling, cadence, max_age, scope) values
  ('database_bytes', 400000000, 'capacity', '45 minutes', 'database'),
  ('storage_bytes', 800000000, 'capacity', '45 minutes', 'storage'),
  ('supabase_uncached_egress', 4000000000, 'month', '3 hours', 'egress'),
  ('supabase_cached_egress', 4000000000, 'month', '3 hours', 'egress'),
  ('r2_storage_bytes', 8000000000, 'capacity', '3 hours', 'media_write'),
  ('r2_class_a', 800000, 'month', '3 hours', 'media_write'),
  ('r2_class_b', 8000000, 'month', '3 hours', 'media_read'),
  ('worker_requests', 80000, 'day', '3 hours', 'media_read'),
  ('github_actions_minutes', null, 'month', '30 hours', 'advisory'),
  ('github_actions_cache_bytes', 10000000000, 'capacity', '30 hours', 'advisory'),
  ('github_actions_artifact_bytes', null, 'capacity', '30 hours', 'advisory'),
  ('fcm_messages', null, 'minute', '30 minutes', 'advisory');

create function fam_private.quota_level(used bigint, ceiling bigint, previous integer)
returns integer language sql immutable set search_path = '' as $$
  select case when ceiling is null then 0
    when used::numeric / ceiling >= case when previous = 4 then .92 else .95 end then 4
    when used::numeric / ceiling >= case when previous >= 3 then .82 else .85 end then 3
    when used::numeric / ceiling >= case when previous >= 2 then .72 else .75 end then 2
    when used::numeric / ceiling >= case when previous >= 1 then .47 else .50 end then 1
    else 0 end;
$$;
revoke all on function fam_private.quota_level(bigint,bigint,integer) from public, anon, authenticated;

create function fam_private.save_quota_metric(metric_name text, amount bigint, measured_at timestamptz,
  period_end timestamptz, measurement_source text)
returns void language plpgsql set search_path = '' as $$
begin
  if amount is null or amount < 0 or measured_at is null or measured_at > now()
    or measurement_source is null or measurement_source not in ('provider', 'database', 'estimate') then
    raise exception 'Invalid quota measurement' using errcode = '22023';
  end if;
  update fam_private.quota_metrics q
  set used = amount, observed_at = measured_at, reset_at = period_end, source = measurement_source,
      reserved_total = case when q.reset_at is distinct from period_end then null
        when q.cadence = 'capacity' and coalesce(q.last_reservation_at, '-infinity'::timestamptz)
          < measured_at - interval '3 hours' then null
        else q.reserved_total end,
      mode = fam_private.quota_level(
        greatest(amount, case when q.reset_at is not distinct from period_end and
          (q.cadence <> 'capacity' or q.last_reservation_at >= measured_at - interval '3 hours')
          then q.reserved_total end), q.ceiling,
        case when q.reset_at is distinct from period_end then 0 else q.mode end)
  where q.metric = metric_name and measured_at > coalesce(q.observed_at, '-infinity'::timestamptz)
    and case when q.cadence = 'capacity' then period_end is null
      else period_end > measured_at end;
end;
$$;
revoke all on function fam_private.save_quota_metric(text,bigint,timestamptz,timestamptz,text)
  from public, anon, authenticated;

-- The separate collector credential can only submit known external quota observations.
create function public.fam_ingest_quota(payload text, signature text)
returns void language plpgsql security definer set search_path = '' as $$
declare secret text; sample jsonb; measured_at timestamptz;
begin
  if payload is null or octet_length(payload) > 2048 or signature is null
    or signature !~ '^[0-9a-f]{64}$' then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'fam_quota_ingest_secret';
  if coalesce(length(secret), 0) < 32 or
    extensions.hmac(convert_to('fam-quota-v1' || chr(10) || payload, 'UTF8'), convert_to(secret, 'UTF8'), 'sha256')
      <> decode(signature, 'hex') then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  sample := payload::jsonb;
  measured_at := (sample->>'observed_at')::timestamptz;
  if measured_at < now() - interval '5 minutes' or sample->>'metric' in ('database_bytes','storage_bytes') then
    raise exception 'Invalid quota measurement' using errcode = '22023';
  end if;
  perform fam_private.save_quota_metric(sample->>'metric', (sample->>'used')::bigint, measured_at,
    (sample->>'reset_at')::timestamptz, sample->>'source');
end;
$$;
revoke all on function public.fam_ingest_quota(text,text) from public, anon, authenticated;
grant execute on function public.fam_ingest_quota(text,text) to anon;

create or replace function fam_private.refresh_quota_guard()
returns void language plpgsql set search_path = '' as $$
declare total_storage bigint;
begin
  perform fam_private.save_quota_metric('database_bytes', pg_database_size(current_database()), now(), null, 'database');
  -- Object metadata is an estimate. Provider billing can include retained versions and other projects.
  select coalesce(sum(case when metadata->>'size' ~ '^[0-9]{1,15}$'
    then (metadata->>'size')::bigint end), 0) into total_storage from storage.objects;
  if exists (select 1 from storage.objects where coalesce(metadata->>'size','') !~ '^[0-9]{1,15}$') then
    return;
  end if;
  perform fam_private.save_quota_metric('storage_bytes', total_storage, now(), null, 'estimate');
end;
$$;
revoke all on function fam_private.refresh_quota_guard() from public, anon, authenticated;

create function fam_private.quota_stale(sample fam_private.quota_metrics)
returns boolean language sql stable set search_path = '' as $$
  select sample.observed_at is null or sample.observed_at + sample.max_age <= now()
    or coalesce(sample.reset_at <= now(), false);
$$;
revoke all on function fam_private.quota_stale(fam_private.quota_metrics) from public, anon, authenticated;

create function fam_private.effective_quota(request_scope text)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(
    coalesce((select manual_mode from fam_private.quota_guard where singleton), 4),
    coalesce((select max(case
        when q.observed_at is null and q.scope = 'egress' then 0
        when fam_private.quota_stale(q) then 4
        else q.mode end)
      from fam_private.quota_metrics q where q.scope in ('database','egress')
        or q.scope = request_scope or (request_scope = 'media_write' and q.scope = 'media_read')), 4)
  );
$$;
revoke all on function fam_private.effective_quota(text) from public, anon, authenticated;
grant execute on function fam_private.effective_quota(text) to authenticated;

create or replace function public.fam_quota_mode()
returns integer language sql stable set search_path = '' as $$
  select fam_private.effective_quota('database');
$$;
revoke all on function public.fam_quota_mode() from public, anon, authenticated;
grant execute on function public.fam_quota_mode() to authenticated;

create function public.fam_media_quota_mode(writing boolean)
returns integer language sql stable set search_path = '' as $$
  select fam_private.effective_quota(case when writing then 'media_write' else 'media_read' end);
$$;
revoke all on function public.fam_media_quota_mode(boolean) from public, anon, authenticated;
grant execute on function public.fam_media_quota_mode(boolean) to authenticated;

-- Reserve worst-case Worker R2 operations atomically across instances.
create function public.fam_reserve_r2(bytes integer, sent_at bigint, signature text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid(); secret text; metric fam_private.quota_metrics%rowtype;
  increment bigint; writing boolean := bytes > 0;
begin
  if uid is null or bytes is null or bytes not between 0 and 2097152 or sent_at is null
    or sent_at < extract(epoch from now()) - 60 or sent_at > extract(epoch from now()) + 15
    or signature is null or signature !~ '^[0-9a-f]{64}$' then return false; end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'fam_r2_quota_secret';
  if coalesce(length(secret), 0) < 32 or extensions.hmac(convert_to(
      concat_ws(chr(10), 'fam-r2-quota-v1', uid, bytes, sent_at), 'UTF8'),
      convert_to(secret, 'UTF8'), 'sha256') <> decode(signature, 'hex') then return false; end if;
  if fam_private.effective_quota(case when writing then 'media_write' else 'media_read' end)
    >= (case when writing then 3 else 4 end) then return false; end if;

  for metric in select * from fam_private.quota_metrics q
    where q.metric = 'r2_class_b' or (writing and q.metric in ('r2_class_a','r2_storage_bytes'))
    order by q.metric for update
  loop
    increment := case when metric.metric = 'r2_storage_bytes' then bytes else 1 end;
    if fam_private.quota_stale(metric) or greatest(metric.used, metric.reserved_total) + increment >=
      metric.ceiling * (case when writing then .85 else .95 end) then return false; end if;
  end loop;

  update fam_private.quota_metrics q
  set reserved_total = greatest(q.used,q.reserved_total) +
      case when q.metric = 'r2_storage_bytes' then bytes else 1 end,
    last_reservation_at = now(),
    mode = fam_private.quota_level(greatest(q.used,q.reserved_total) +
      case when q.metric = 'r2_storage_bytes' then bytes else 1 end, q.ceiling, q.mode)
  where q.metric = 'r2_class_b' or (writing and q.metric in ('r2_class_a','r2_storage_bytes'));
  return true;
end;
$$;
revoke all on function public.fam_reserve_r2(integer,bigint,text) from public, anon, authenticated;
grant execute on function public.fam_reserve_r2(integer,bigint,text) to authenticated;

create function fam_private.read_quota_dashboard(sid uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if auth.uid() is null or not fam_private.fam_is_admin(sid) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'mode', fam_private.effective_quota('database'),
    'metrics', jsonb_agg(jsonb_build_object(
      'id', q.metric, 'used', q.used, 'estimated_upper', greatest(q.reserved_total,q.used),
      'limit', q.ceiling, 'checked_at', q.observed_at,
      'reset_at', q.reset_at, 'cadence', q.cadence, 'scope', q.scope, 'source', q.source,
      'stale', fam_private.quota_stale(q), 'mode', case when fam_private.quota_stale(q) then null else q.mode end
    ) order by q.metric),
    'database_bytes', max(q.used) filter (where q.metric = 'database_bytes' and not fam_private.quota_stale(q)),
    'checked_at', max(q.observed_at) filter (where q.metric = 'database_bytes')
  ) into result from fam_private.quota_metrics q;
  return result;
end;
$$;
revoke all on function fam_private.read_quota_dashboard(uuid) from public, anon, authenticated;
grant execute on function fam_private.read_quota_dashboard(uuid) to authenticated;
create or replace function public.fam_quota_dashboard(sid uuid)
returns jsonb language sql stable set search_path = '' as $$
  select fam_private.read_quota_dashboard(sid);
$$;
revoke all on function public.fam_quota_dashboard(uuid) from public, anon, authenticated;
grant execute on function public.fam_quota_dashboard(uuid) to authenticated;

drop policy if exists quota_posts_read on public.posts;
create policy quota_posts_read on public.posts as restrictive for select to authenticated
  using ((select public.fam_quota_mode()) < 4 or fam_private.fam_is_admin(school_id));

-- Triggers cover both direct writes and existing SECURITY DEFINER RPCs. Moderation and deletions stay available.
create function fam_private.enforce_community_quota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and fam_private.effective_quota('database') >= 3 then
    raise exception 'Community quota limited' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function fam_private.enforce_community_quota() from public, anon, authenticated;
create trigger fam_quota_posts before insert or update on public.posts
  for each row execute function fam_private.enforce_community_quota();
create trigger fam_quota_comments before insert or update on public.post_comments
  for each row execute function fam_private.enforce_community_quota();
create trigger fam_quota_likes before insert on public.post_likes
  for each row execute function fam_private.enforce_community_quota();
create trigger fam_quota_bookmarks before insert on public.post_bookmarks
  for each row execute function fam_private.enforce_community_quota();
create trigger fam_quota_votes before insert on public.post_poll_votes
  for each row execute function fam_private.enforce_community_quota();

create policy fam_profile_media_quota_insert on storage.objects as restrictive for insert to authenticated
  with check (bucket_id <> 'fam-avatars' or (select fam_private.effective_quota('storage')) < 3);
create policy fam_profile_media_quota_update on storage.objects as restrictive for update to authenticated
  using (bucket_id <> 'fam-avatars' or (select fam_private.effective_quota('storage')) < 3)
  with check (bucket_id <> 'fam-avatars' or (select fam_private.effective_quota('storage')) < 3);

select fam_private.refresh_quota_guard();
-- Production already has pg_cron. Install in the hosted staging project before applying.
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
  end if;
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('fam-quota-guard-hourly','*/15 * * * *','select fam_private.refresh_quota_guard()');
  end if;
end;
$$;
commit;
