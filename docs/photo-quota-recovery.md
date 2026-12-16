# Independent photo quota recovery

The existing GitHub quota-observations workflow remains the backup. The daily Workers
counter can expire at 00:00 UTC; the bounded read-only database grace protects safe
R2 reads for up to two hours (fresh low R2 reading, at most 2,000 additional reservations).
Uploads remain fail-closed and high usage, stale R2 readings, database/egress blocks,
and explicit admin restrictions still win. No fake observations are written.

For a truly independent schedule, configure a dedicated **Account Analytics: Read**
Cloudflare token restricted to the FAM account and store it in the repository Actions
secret `FAM_CF_ANALYTICS_TOKEN`. Never reuse the Cloudflare deploy token. Confirm
Workers Free before running **Deploy independent FAM quota monitor** on the tested main
commit. The workflow verifies real authenticated telemetry before installing the
isolated cron-only `fam-quota-monitor` Worker. No public route, R2 binding, actual
image access or changes to the active media Worker. The schedule invokes it 144
times per day and each successful invocation makes five HTTPS subrequests.

Verify scheduled executions publish fresher real metrics for worker_requests,
r2_class_a, r2_class_b and r2_storage_bytes. A missing provider observation never
becomes a measured zero. For rollback, remove only the monitor's cron schedule;
retain the existing GitHub workflow. Deployment is not automatic.
