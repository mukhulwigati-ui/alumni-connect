begin;

-- Egress that has never been measured is unknown, not zero. It holds a
-- conservative floor of mode 1 (slower polling) without switching photos to
-- manual loading. Measured values, expired measurements, the manual override
-- and every other metric keep their existing restrictions.
create or replace function fam_private.effective_quota(request_scope text)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(
    coalesce((select manual_mode from fam_private.quota_guard where singleton), 4),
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
