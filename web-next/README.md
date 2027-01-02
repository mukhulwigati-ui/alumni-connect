# FAMEDIA web candidate (milestone 2)
**Not a production build.** This isolated SvelteKit preview is a baseline for the web migration. The current Flutter web, Android, Cloudflare Worker, database, Auth, invitation and Play flows remain unchanged. The preview is intentionally noindex and physically refuses all non-loopback Supabase endpoints. It does not support real credentials.

Run with Node 22/24: npm ci; npm run check; npm run build; npm test.
Tests start a loopback-only synthetic Auth/REST fixture backed by PGlite (PostgreSQL WASM), applying all 67 actual repository migrations with the existing isolated extension bootstrap. Data queries run under transaction-local authenticated role and synthetic subject. Private photo reads execute the unchanged Media Worker and actual quota reservation RPC with an in-memory mock R2 binding; no production data, secrets or external provider calls. The fixture does not replace the full hosted Supabase/PostgREST/Cloudflare runtime test. To see the candidate in a local browser run these in separate terminals:

    node tests/fixture.mjs 4311
    HOST=127.0.0.1 PORT=4312 ORIGIN=http://127.0.0.1:4312 FAM_PREVIEW_SUPABASE_URL=http://127.0.0.1:4311 FAM_PREVIEW_SUPABASE_KEY=sb_publishable_fixture_test node build/index.js

Open http://127.0.0.1:4312. Synthetic example: approved@example.invalid / synthetic-only. The fixture is deliberately not suitable for Internet exposure. Optional browser smoke: install Playwright and Chromium; run python tests/browser-smoke.py while both processes are running. No production flags or deploy workflow are provided.

## Measurements (2 Jan 2027)
Production JavaScript Flutter before this candidate: median 5.341s until usable login, about 2.928 MB network bytes, three clean mobile-viewport probes. Local SvelteKit prototype: median 0.584s including 500ms network-idle wait, 52ms median first contentful paint, about 83.3KB received, median ~89ms synthetic login-to-feed. Three actual Chromium mobile viewport trials, all login/logout OK, nine portrait/landscape/square image decodes at original aspect ratio, no reported page errors; private photo unavailable after logout. Local data and network are much simpler, and UI incomplete; these figures are **not** a production speed comparison or a GTmetrix grade. Confirm realistic parity before cutover.

SvelteKit 3.7.1 and patched ws 8.23.4 are pinned: npm audit found zero known vulnerabilities on 2 Jan. Node and Cloudflare builds succeeded locally; 14 HTTP integration tests pass on actual migrated PostgreSQL policies and actual Media Worker logic with synthetic Auth and mock object store. No real hosted runtime or production data has been accessed. Type check: 0 errors, 1 Svelte deprecation warning for enhanced form action.

One cold approved feed makes six database/Auth calls (verification, quota, membership, limited posts, media quota, batched authors). Each requested photo uses the existing Worker's one Auth call + one RLS query + one real quota reservation RPC + one mock R2 GET. No redundant proxy auth call and no R2 read for rejected identities or quota denial. Dynamic private responses are no-store; photos are lazy loaded, 2 MiB bounded, origin-preserving, manual in mode ≥4, and retry only on user click. The preview adds a server hop per photo: measure full Worker budget before any production decision.

Read [migration and release gates](docs/migration.md).
