import {redirect} from '@sveltejs/kit';
import type {PageServerLoad} from './$types';
import {loadFeed} from '#lib/server/feed.ts';
export const load: PageServerLoad = async ({locals}) => {
 const user = await locals.verifiedUser();
 if (!user || !locals.supabase) redirect(303,'/');
 try { return await loadFeed(locals.supabase,user); }
 catch { return {state:'unavailable' as const}; }
};
