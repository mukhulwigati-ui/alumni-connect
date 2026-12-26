# Alumni invitation operator runbook

The production-only dispatcher and import ledger predate this migration. Do not run
on a general CI database. The migration changes only the existing dispatcher;
it does not enable dispatch, schedule a job, alter SMTP, send mail, edit membership
roles or create accounts. Only explicit operator activation can do so.

## Preflight (no recipients or credentials in logs)
- Confirm existing mode is disabled and no queued/sending rows. Verify the
  official invite template goes to the password-setting activation page, link
  tracking is off, and the configured provider has sufficient daily quota.
- Review Brevo hard-bounces, blocked/unsubscribed recipients against the ready
  roster in a private operational session. Hold any affected source rows for
  manual review before dispatch; never add addresses to GitHub.
- Confirm the provider's actual daily remaining credits and preserve ordinary
  auth capacity. Max 280 attempts per rolling 24h **and** WIB calendar day,
  max 24/h, max 4/batch. If the provider has fewer available credits than
  280 + desired reserve, reduce planned activation attempts or pause earlier.
  The DB cannot read provider-wide usage; monitor it independently.
- Inspect effective privileges without reading queue rows or headers:
```sql
select n.nspname, c.relname, c.relrowsecurity,
  has_any_column_privilege('anon',c.oid,'SELECT') as anon_read,
  has_any_column_privilege('authenticated',c.oid,'SELECT') as authenticated_read
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='net' and c.relname in ('http_request_queue','_http_response');
```
Require both roles to have no effective SELECT/INSERT/UPDATE/DELETE/TRUNCATE
privileges on either table. If extension grant drift exists, DO NOT activate;
use the authorized table owner to remediate the previous
`20261213155554_fam_restrict_internal_http_queue.sql` restriction while
retaining trusted worker grants, then recheck. Do not rely on an unexposed
schema alone. The dispatcher also checks those privileges itself.

## Controlled rollout
1. Review and apply the disabled migration. Verify owner-only dispatcher ACL.
2. Choose one eligible source row privately; set control `mode='pilot'`,
   `pilot_source_row` to that row, and `enabled_at=now(),updated_at=now()`.
   Call the private dispatcher once as postgres. It queues only one attempt
   and disables pilot mode automatically. No cron yet.
3. Inspect aggregate ledger counts and Brevo transactional log status; verify
   the invite's activation path and no unexpected account changes. SMTP/API
   acceptance is not proof of inbox delivery. Review failed or ambiguous
   rows manually; never clear their attempt count or resend blindly.
4. Only after successful pilot and quota review, set `mode='bulk'`,
   `enabled_at=now(),updated_at=now(),pilot_source_row=null`, and use one
   postgres cron job calling `select fam_private.dispatch_alumni_invites();`
   every 10 minutes. Verify first batch before leaving unattended.
5. Monitor provider credits and ledger each run/day; set mode disabled and
   unschedule on exhaustion or errors. The function disables itself on stale
   inflight work, rate limits, any uncertain/failed attempt since enable time,
   or insecure queue privileges. Fresh inflight work blocks further picks.
   Never reset enabled_at after a failure without review. Recheck controls
   before manually re-enabling; it is not automatic.

## Verification
A read-only VALUES query against PostgreSQL validated 10 status/guard cases
(fresh queued/sending, stale queued including prior activation, rate-limit,
uncertain, missing completion, success, older reviewed failure, missing
enabled_at), and 6 numeric cap boundaries (4, remaining hourly/daily slots,
exhaustion, over-limit). No recipients, secret values or live sends were tested.
Database migration and controlled pilot still require operator verification.
