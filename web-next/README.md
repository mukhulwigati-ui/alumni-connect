# FAMEDIA web candidate (milestone 1)
**Not a production build.** This isolated SvelteKit preview is a baseline for the web migration. The current Flutter web, Android, Cloudflare Worker, database, Auth, invitation and Play flows remain unchanged. The preview is intentionally noindex and physically refuses all non-loopback Supabase endpoints. It does not support real credentials.

Run with Node 22/24: npm ci; npm run check; npm run build; npm test.
Tests start an isolated loopback mock implementing the subset of Supabase Auth and data REST contracts used by the actual SDK; no production data, secrets or network calls. Test fixture is not a backend or authorization replacement. To see the candidate in a local browser run these in separate terminals:

    node tests/fixture.mjs 4311
    HOST=127.0.0.1 PORT=4312 ORIGIN=http://127.0.0.1:4312 FAM_PREVIEW_SUPABASE_URL=http://127.0.0.1:4311 FAM_PREVIEW_SUPABASE_KEY=sb_publishable_fixture_test node build/index.js

Open http://127.0.0.1:4312. Synthetic example: approved@example.invalid / synthetic-only. The fixture is deliberately not suitable for Internet exposure. Optional browser smoke: install Playwright and Chromium; run python tests/browser-smoke.py while both processes are running. No production flags or deploy workflow are provided.

## Measurements (2 Jan 2027)
Production JavaScript Flutter before this candidate: median 5.341s until usable login, about 2.928 MB network bytes, three clean mobile-viewport probes. Local SvelteKit prototype: median 0.682s including 500ms network-idle wait, 64ms median first contentful paint, about 83.1KB received, median ~84ms synthetic login-to-feed. Three actual Chromium mobile viewport trials, all login/logout OK, no reported page errors. Local data and network are much simpler, and UI incomplete; these figures are **not** a production speed comparison or a GTmetrix grade. Confirm realistic parity before cutover.

SvelteKit 3.7.1 and patched ws 8.23.4 are pinned: npm audit found zero known vulnerabilities on 2 Jan. Node and Cloudflare builds succeeded locally; no Cloudflare deployment or real runtime/DB test has occurred. Type check: 0 errors, 1 Svelte deprecation warning for enhanced form action.

Read [migration and release gates](docs/migration.md).
