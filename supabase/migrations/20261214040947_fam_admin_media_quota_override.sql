begin;

create table fam_private.quota_media_override (
  singleton boolean primary key default true check (singleton),
  mode integer not null default 0 check (mode in (0,2,3,4)),
  expires_at timestamptz,
  check ((mode = 0) = (expires_at is null))
);
insert into fam_private.quota_media_override (singleton) values (true);
create table fam_private.quota_media_override_audit (
  id bigint generated always as identity primary key,
  changed_at timestamptz not null default now(),
  actor_id uuid not null,
  previous_mode integer not null,
  mode integer not null,
  expires_at timestamptz,
  reason text not null check (char_length(reason) between 8 and 240)
);
alter table fam_private.quota_media_override enable row level security;
alter table fam_private.quota_media_override_audit enable row level security;
revoke all on fam_private.quota_media_override, fam_private.quota_media_override_audit
from public, anon, authenticated;

create or replace function fam_private.set_media_quota_override(sid uuid, requested_mode integer, reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  explanation text := btrim(reason);
  previous integer;
  expiry timestamptz;
begin
  -- Media capacity is shared account-wide. Only an approved FAM admin can set the floor.
  if caller is null or sid is distinct from '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
     or not fam_private.fam_is_admin(sid) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if requested_mode is null or requested_mode not in (0,2,3,4)
     or explanation is null or char_length(explanation) not between 8 and 240 then
    raise exception 'Invalid media override' using errcode = '22023';
  end if;
  expiry := case when requested_mode <> 0 then now() + interval '2 hours' end;
  select case when expires_at > now() then mode else 0 end into strict previous
    from fam_private.quota_media_override where singleton for update;
  update fam_private.quota_media_override
    set mode = requested_mode, expires_at = expiry where singleton;
  insert into fam_private.quota_media_override_audit(actor_id, previous_mode, mode, expires_at, reason)
    values(caller, previous, requested_mode, expiry, explanation);
end;
$$;
revoke all on function fam_private.set_media_quota_override(uuid,integer,text) from public, anon, authenticated;
grant execute on function fam_private.set_media_quota_override(uuid,integer,text) to authenticated;

create function public.fam_set_media_quota_override(sid uuid, requested_mode integer, reason text)
returns void language sql set search_path = '' as $$
  select fam_private.set_media_quota_override(sid, requested_mode, reason);
$$;
revoke all on function public.fam_set_media_quota_override(uuid,integer,text) from public, anon, authenticated;
grant execute on function public.fam_set_media_quota_override(uuid,integer,text) to authenticated;

create or replace function fam_private.effective_quota(request_scope text)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(
    coalesce((select manual_mode from fam_private.quota_guard where singleton), 4),
    case when request_scope in ('media_read','media_write') then
      coalesce((select mode from fam_private.quota_media_override where singleton and expires_at > now()), 0)
    else 0 end,
    coalesce((select max(case
        when q.observed_at is null and q.scope = 'egress' then 1
        when fam_private.quota_stale(q) then 4
        else q.mode end)
      from fam_private.quota_metrics q where q.scope in ('database','egress')
        or q.scope = request_scope or (request_scope = 'media_write' and q.scope = 'media_read')), 4)
  );
$$;
revoke all on function fam_private.effective_quota(text) from public, anon, authenticated;
grant execute on function fam_private.effective_quota(text) to authenticated;

-- Admin dashboard: expose the media and manual modes and whether each metric
-- has ever been measured. The administrator check is unchanged.
create or replace function fam_private.read_quota_dashboard(sid uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if auth.uid() is null or not fam_private.fam_is_admin(sid) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'mode', fam_private.effective_quota('database'),
    'media_read_mode', fam_private.effective_quota('media_read'),
    'media_write_mode', fam_private.effective_quota('media_write'),
    'manual_mode', (select manual_mode from fam_private.quota_guard where singleton),
    'media_override', (select jsonb_build_object(
       'mode', case when expires_at > now() then mode else 0 end,
       'expires_at', case when expires_at > now() then expires_at end
     ) from fam_private.quota_media_override where singleton),
    'metrics', jsonb_agg(jsonb_build_object(
      'id', q.metric, 'used', q.used, 'estimated_upper', greatest(q.reserved_total,q.used),
      'limit', q.ceiling, 'checked_at', q.observed_at,
      'reset_at', q.reset_at, 'cadence', q.cadence, 'scope', q.scope, 'source', q.source,
      'measured', q.observed_at is not null,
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

commit;
