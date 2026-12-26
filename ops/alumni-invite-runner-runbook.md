# Private runner replacement for invitation transport

This replaces the previous proposals, rather than layering senders. The old
credential-bearing pg_net dispatcher is replaced by an inert function. No
HTTP extension, cron, production API role, SMTP, tester, password or membership
change. Existing scoped Vault credentials go directly into trusted ephemeral
runner memory via the owner's existing production DB GitHub secret; no
secrets in repository, command arguments, output, artifacts or database
network queue. Fixed official HTTPS endpoint; no redirects, proxies or retry.

Apply only after CI, code review and operator approval. Requires disabled mode,
no in-flight rows, no old cron. Confirm only reviewed main can invoke production
workflow and only trusted maintainers have write access; use a protected
GitHub environment if available. Never run with production secrets on PR code.
Read-only manual workflow preflight must pass; it checks project TLS, ACL,
logging and existing secret metadata.

Pilot: privately select eligible source row and set pilot mode with fresh
enabled_at; manually dispatch one reviewed main workflow. Check aggregate
ledger, Supabase Auth acceptance, Brevo delivery status and normal app auth.
Never blindly retry; if run fails, check disabled controller and ledger.
A run interrupted after commit cannot replay previous queue, stale state
stops future claims. Provider acceptance does not prove inbox delivery.

After verified pilot, enable bulk only with explicit approval. Manual runs
claim max 4, max 24/hour, max 280 rolling 24h and 280 WIB calendar day.
Actual provider quota includes other authentication mail; reserve 20 credits
where possible and pause earlier if necessary. Check hard-bounce/blocked/
opt-out intersection privately. The reviewed ten-minute GitHub schedule is enabled only when the controller
mode is bulk; scheduled calls cannot claim pilot rows, and a second bulk-mode
check occurs before credential preparation. Manual preflight is still the
default; manual dispatch is used for a single pilot. Keep controller disabled
until the pilot and provider allowance are verified. GitHub schedules are not
exact; missing or delayed ticks are acceptable, never catch up beyond limits.
Disabling prevents further claims; one already-authorized in-flight bulk
batch may finish. Do not set pilot mode while a bulk batch is in flight. Ordinary Auth
remains unaffected. The phase-two pre-send check excludes any Auth identity
already observed; the separate GoTrue call cannot be atomic with concurrent
unconfirmed sign-up. The official API rejects confirmed existing accounts.

The separate CI checks run against a network-isolated synthetic PostgreSQL
container and mock HTTPS/SQL Python tests. No live credentials or sends.

New functions live in dedicated postgres-only fam_invite_runner_private schema. Existing fam_private access is unchanged; legacy dispatcher remains inert and non-executable by API roles.
