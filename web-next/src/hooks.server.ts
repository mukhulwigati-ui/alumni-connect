import { createServerClient } from '@supabase/ssr';
import type { Handle } from '@sveltejs/kit/hooks';
import { fixtureConfig } from '#lib/server/preview-config.ts';

export const handle: Handle = async ({ event, resolve }) => {
 const config = fixtureConfig();
 event.locals.supabase = config ? createServerClient(config.url, config.key, {
  cookieOptions: { name: 'fam-preview-auth', path: '/', httpOnly: true, sameSite: 'lax', secure: event.url.protocol === 'https:' },
  cookies: {
   getAll: () => event.cookies.getAll(),
   setAll: (cookies) => {
    for (const { name, value, options } of cookies) event.cookies.set(name, value, { ...options, path: '/', httpOnly: true, sameSite: 'lax', secure: event.url.protocol === 'https:' });
   }
  },
  // A single client per HTTP request, never shared across users.
  auth: { autoRefreshToken: false, experimental:{appendPkceFlowIdToRedirects:true} }
 }) : null;
 let userPromise: ReturnType<App.Locals['verifiedUser']> | undefined;
 event.locals.verifiedUser = () => userPromise ??= (async () => {
  // Verify remotely; the cookie alone is not authorization.
  const db = event.locals.supabase;
  if (!db || !event.cookies.getAll().some(c => c.name === 'fam-preview-auth' || c.name.startsWith('fam-preview-auth.'))) return null;
  try {
   const {data,error} = await db.auth.getUser();
   return error ? null : data.user;
  } catch { return null; }
 })();
 const response = await resolve(event);
 response.headers.set('cache-control', 'private, no-store, max-age=0');
 response.headers.set('x-robots-tag', 'noindex, nofollow, noarchive, nosnippet');
 response.headers.set('referrer-policy', event.url.pathname.startsWith('/auth/') ? 'no-referrer' : 'same-origin');
 response.headers.set('x-content-type-options', 'nosniff');
 response.headers.set('x-frame-options', 'DENY');
 return response;
};
