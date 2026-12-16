-- Keep photo reads available during a short delay in the daily Workers counter.
-- Do not fabricate a provider observation or relax storage, database, egress,
-- explicit emergency restrictions, or upload protection.
create or replace function fam_private.effective_quota(request_scope text)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(
    coalesce((select manual_mode from fam_private.quota_guard where singleton), 4),
    case when request_scope in ('media_read','media_write') then
      coalesce((select mode from fam_private.quota_media_override where singleton and expires_at > now()), 0)
    else 0 end,
    coalesce((select max(case
        when q.observed_at is null and q.scope = 'egress' then 1
        -- Grace only on the read side, at the daily counter rollover, with a
        -- recent low-use provider sample and independently fresh R2 accounting.
        when request_scope = 'media_read' and q.metric = 'worker_requests'
          and q.source = 'provider' and q.mode <= 1 and q.used <= q.ceiling * .10
          and q.reset_at <= now() and q.reset_at > now() - interval '2 hours'
          and q.observed_at >= q.reset_at - interval '1 hour'
          and q.observed_at < q.reset_at
          and exists (
            select 1 from fam_private.quota_metrics r
            where r.metric = 'r2_class_b'
              and not fam_private.quota_stale(r)
              and r.mode <= 1 and r.used is not null
              and greatest(r.used, r.reserved_total) < r.ceiling * .10
              and greatest(r.used,r.reserved_total) - r.used < 2000
          ) then greatest(q.mode, 1)
        when fam_private.quota_stale(q) then 4
        else q.mode end)
      from fam_private.quota_metrics q where q.scope in ('database','egress')
        or q.scope = request_scope or (request_scope = 'media_write' and q.scope = 'media_read')), 4)
  );
$$;
