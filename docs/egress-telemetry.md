# FAM: automatic advisory Supabase bandwidth

The free Supabase Management API does not expose the organization billing totals for Cached Egress and Egress. The organization Usage page remains authoritative. Do not use private Dashboard endpoints, scraped login sessions, log request counts as bytes, or upgrade the plan.

## What is automatically measured
- The Flutter app wraps the existing Supabase SDK HTTP client and sums response body bytes actually consumed, with no extra response buffering, no raw content, and no URL retention.
- Only approved-member application sessions are measured. Data API/Auth/other HTTP is classified as uncached. Storage is classified as cached only on a visible HIT header; missing or ambiguous cache headers stay unclassified.
- SDK traffic from updated web/Android clients only; no direct/native image loads, Realtime/WebSocket, direct SQL, Cloudflare Worker calls, old APKs, network/protocol overhead, or other project traffic. Decoded response bytes need not equal billing bytes.
- At most one small aggregate RPC per 15 minutes in an active nonempty session (piggybacks on existing timer; no additional background polling). Server checks membership, caps each aggregate at 256 MB, uses a shared per-user 5-minute write limit, stores one daily total, and retains up to 61 calendar days. Unsent/ambiguous failed batches, caps, short sessions and unavailable cache metadata may undercount.
- Admin FAM automatically refreshes when its page is foregrounded. The display shows a rolling 30-day observation with last report and first observation, not a billing cycle.
- The app estimate is advisory only and does not write the authoritative quota metrics, lift their unknown/stale handling, or automatically trigger restrictive modes. Only official, independently verified measurements should control the egress quota.

## Preflight
Run the existing Postgres quota tests and Flutter test suite. Apply the migration in staging, verify ACLs and rate limiting in rollback-isolated fixtures; then apply to production before the web release. Open Admin FAM as an administrator and allow an updated approved-member client to report; the first report is due on an existing two-minute active-session timer. Admin display refreshes every five minutes when visible.

Migration history: staging recorded `20261215230625`, production recorded `20261215231118`; the repository filename matches production. The additive migration is replay-safe for the staging version mismatch.
