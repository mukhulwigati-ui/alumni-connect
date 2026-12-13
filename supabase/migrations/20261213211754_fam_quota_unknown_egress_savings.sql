begin;

-- Missing egress measurements should enable bandwidth savings without taking
-- existing clients offline. An expired measurement still fails closed.
create or replace function fam_private.effective_quota(request_scope text)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(
    coalesce((select manual_mode from fam_private.quota_guard where singleton), 4),
    coalesce((select max(case
        when q.observed_at is null and q.scope = 'egress' then 2
        when fam_private.quota_stale(q) then 4
        else q.mode end)
      from fam_private.quota_metrics q where q.scope in ('database','egress')
        or q.scope = request_scope or (request_scope = 'media_write' and q.scope = 'media_read')), 4)
  );
$$;
revoke all on function fam_private.effective_quota(text) from public, anon, authenticated;
grant execute on function fam_private.effective_quota(text) to authenticated;

commit;
