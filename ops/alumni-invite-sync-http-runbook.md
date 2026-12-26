# Two-phase production invitation transport (alternative to pg_net)

Do not install on a general CI database. This is an alternative to the
pg_net dispatcher change, **not** an additive second sender. Applies only
to an existing production import/control ledger in disabled mode.

## Safety and verification gates

- The project must support the vendor's documented HTTP extension enable flow.
  See https://supabase.com/docs/guides/database/extensions/http. The migration
  installs 1.6 in extensions and revokes execution only on its own member
  functions. If any API role retains execution or postgres cannot execute,
  it raises and rolls back. Never attempt privileged role elevation.
- From a separate read-only transaction verify
  `select fam_private.alumni_invite_http_acl_safe();` returns true, check owner
  and effective execute ACLs of all three private functions, and verify the
  extension schema is not exposed through the Data API. Verify pgaudit
  parameters, statement parameter logging on error, and nested explain
  logging are off. No requests are made by migration.
- In isolated test database with no real data or credentials, verify extension
  installation and ACL revocation; use a local mocked HTTPS endpoint with
  synthetic invite ledger to test success, error, timeout, stale work, role
  denial, no overlap, quota boundaries, and existing Auth appearing between
  claim/send. The production URL is fixed; only replace it in an isolated
  fixture. No mock test against production endpoints. Production preflight
  may use a harmless no-secret non-invite HTTPS probe (not the real sender).
- Verify activation email template and provider capacity, check hard bounce/
  blocked/opt-out intersection privately. Provider quota includes ordinary
  Auth sends: maintain a 20-credit reserve where possible. Caps count attempts
  (24/hour, 280 rolling day, 280 WIB calendar day, four per batch). If actual
  provider remaining credits are lower, pause earlier. Never reset attempted
  rows or resend an ambiguous attempt.
- The existing Edge worker claims queue rows atomically and only invites rows
  with the expected batch, state and attempt. Phase one has no outbound call;
  phase two rechecks Auth immediately before network. The official Auth
  endpoint rejects existing confirmed accounts; concurrent new unconfirmed
  signup between recheck and official invite cannot be made atomic across
  two services. Do not claim absolute race freedom. For further reduction,
  use single-recipient scheduling or verify a narrow per-row Edge recheck.
- Synchronous request uses existing Vault values in local function memory,
  a fixed HTTPS destination and JSON batch UUID, connection timeout 3s,
  total 45s; no URL, credential, response body, or raw errors logged.
  There is no request persisted in pg_net. No row locks over the network:
  both phases use the same transaction-scoped advisory lock; Edge controls
  its own ledger locks. Successful send is verified by aggregate ledger.
  A request can be in flight when operator disables; pause prevents further
  batches. Stale/unknown/error states disable rather than retry. Do not
  repeat a manually cancelled or failed sender.

## Operator pilot and scheduling (not part of migration)

1. Verify all gates before any send. Keep cron absent. Choose an eligible
   source row privately, update control mode pilot and enabled_at/updated_at
   and pilot_source_row.
2. Call `select fam_private.dispatch_alumni_invites();` as postgres;
   commit, verify aggregate one queued row. This function now only queues.
3. In a **separate** transaction call
   `select fam_private.send_queued_alumni_invites();` as postgres once.
   Verify one sent ledger count, pilot disabled, Brevo status and template.
4. After verified successful pilot and review of actual quota, set bulk
   enabled_at and mode. Use distinct cron jobs: phase 1 every ten minutes
   (`0,10,20,30,40,50 * * * *`), phase 2 one minute later
   (`1,11,21,31,41,51 * * * *`). Commands are the above respective
   functions. Confirm first complete batch and no overlap before leaving.
5. Monitor actual quota, errors, queue/pilot state. Disable and unschedule
   both jobs after exhaustion, suspicious delivery or unexpected error.
   Stale work halts phase one; fresh work blocks more claims. Review any
   attempts before re-enabling. Only explicit operator action enables sending.

Read-only status/cap truth-table checks in PostgreSQL previously passed.
Actual extension install, isolation tests and a non-sending probe remain
required. No production mutation or mail send is performed by this PR.
