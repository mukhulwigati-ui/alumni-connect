-- Advisory-only FAM SDK HTTP response-body observations, not provider billing.
-- One bounded rate-limit row per user; one aggregate row per UTC day.
create table if not exists fam_private.app_egress_reporters (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_report_at timestamptz not null
);
create table if not exists fam_private.app_egress_daily (
  day date primary key,
  uncached_bytes bigint not null check (uncached_bytes >= 0),
  cached_bytes bigint not null check (cached_bytes >= 0),
  unclassified_bytes bigint not null check (unclassified_bytes >= 0),
  reports bigint not null check (reports > 0),
  first_report_at timestamptz not null,
  last_report_at timestamptz not null
);
alter table fam_private.app_egress_reporters enable row level security;
alter table fam_private.app_egress_daily enable row level security;
revoke all on fam_private.app_egress_reporters, fam_private.app_egress_daily from public, anon, authenticated, service_role;

create or replace function fam_private.report_app_egress(sid uuid, uncached bigint, cached bigint, unclassified bigint)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  observed timestamptz := clock_timestamp();
  reporting_day date := (observed at time zone 'UTC')::date;
  accepted boolean;
begin
  if uid is null or sid is null or not fam_private.is_approved_member(sid) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  -- Limit one sample to 256 MB and check each input before summing.
  if uncached is null or cached is null or unclassified is null
    or uncached not between 0 and 256000000
    or cached not between 0 and 256000000
    or unclassified not between 0 and 256000000 then
    raise exception 'Invalid observation' using errcode = '22023';
  end if;
  if uncached + cached + unclassified not between 1 and 256000000 then
    raise exception 'Invalid observation' using errcode = '22023';
  end if;
  -- Server-side rate limit across devices and retries. No client timestamps.
  insert into fam_private.app_egress_reporters as reporter(user_id,last_report_at)
    values(uid,observed)
    on conflict(user_id) do update set last_report_at=excluded.last_report_at
    where reporter.last_report_at <= observed - interval '5 minutes'
    returning true into accepted;
  if accepted is distinct from true then return false; end if;
  insert into fam_private.app_egress_daily as d(day,uncached_bytes,cached_bytes,unclassified_bytes,reports,first_report_at,last_report_at)
    values(reporting_day,uncached,cached,unclassified,1,observed,observed)
    on conflict(day) do update set
      uncached_bytes=d.uncached_bytes+excluded.uncached_bytes,
      cached_bytes=d.cached_bytes+excluded.cached_bytes,
      unclassified_bytes=d.unclassified_bytes+excluded.unclassified_bytes,
      reports=d.reports+1,first_report_at=least(d.first_report_at,excluded.first_report_at),
      last_report_at=greatest(d.last_report_at,excluded.last_report_at);
  -- Bounded rolling history. No request paths, body contents, or tokens stored.
  delete from fam_private.app_egress_daily where day < reporting_day - 60;
  return true;
end;
$$;
revoke all on function fam_private.report_app_egress(uuid,bigint,bigint,bigint) from public, anon, authenticated, service_role;
grant execute on function fam_private.report_app_egress(uuid,bigint,bigint,bigint) to authenticated;

create or replace function public.fam_report_app_egress(sid uuid, uncached bigint, cached bigint, unclassified bigint)
returns boolean language sql set search_path = '' as $$
  select fam_private.report_app_egress(sid,uncached,cached,unclassified);
$$;
revoke all on function public.fam_report_app_egress(uuid,bigint,bigint,bigint) from public, anon, authenticated, service_role;
grant execute on function public.fam_report_app_egress(uuid,bigint,bigint,bigint) to authenticated;

create or replace function fam_private.read_app_egress(sid uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if auth.uid() is null or not fam_private.fam_is_admin(sid) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'source','app_http_body_estimate',
    'window_start', (now() at time zone 'UTC')::date - 29,
    'first_observed', min(first_report_at),
    'last_observed', max(last_report_at),
    'uncached_bytes', sum(uncached_bytes),
    'cached_bytes', sum(cached_bytes),
    'unclassified_bytes', sum(unclassified_bytes),
    'reports', sum(reports)
  ) into result from fam_private.app_egress_daily
  where day >= (now() at time zone 'UTC')::date - 29;
  return result;
end;
$$;
revoke all on function fam_private.read_app_egress(uuid) from public, anon, authenticated, service_role;
grant execute on function fam_private.read_app_egress(uuid) to authenticated;

-- Preserve all existing official observations/controls, add advisory data separately.
create or replace function public.fam_quota_dashboard(sid uuid)
returns jsonb language sql stable set search_path = '' as $$
  select fam_private.read_quota_dashboard(sid) ||
    jsonb_build_object('app_egress', fam_private.read_app_egress(sid));
$$;
revoke all on function public.fam_quota_dashboard(uuid) from public, anon, authenticated;
grant execute on function public.fam_quota_dashboard(uuid) to authenticated;
