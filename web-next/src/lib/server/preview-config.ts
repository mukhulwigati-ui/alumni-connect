import { FAM_PREVIEW_SUPABASE_URL, FAM_PREVIEW_SUPABASE_KEY } from '$app/env/private';

// Milestone 1 only: never bind this candidate to production, even accidentally.
// Replace this gate only in a separately reviewed staging integration.
export function fixtureConfig() {
 const url = FAM_PREVIEW_SUPABASE_URL;
 const key = FAM_PREVIEW_SUPABASE_KEY;
 if (!url || !key) return null;
 let parsed: URL;
 try { parsed = new URL(url); } catch { return null; }
 if (parsed.protocol !== 'http:' || parsed.hostname !== '127.0.0.1' || parsed.username || parsed.password || parsed.pathname !== '/' || parsed.search || parsed.hash || !key.startsWith('sb_publishable_fixture_')) return null;
 return { url: parsed.origin, key };
}
