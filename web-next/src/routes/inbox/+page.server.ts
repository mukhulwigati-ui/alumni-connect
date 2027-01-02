import {error,redirect} from '@sveltejs/kit';
import type {PageServerLoad} from './$types';
import {approvedAccess,availableProfileMedia} from '#lib/server/members.ts';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
import {messageId,safeCount} from '#lib/server/inbox.ts';
export const load:PageServerLoad=async({locals,url})=>{
 const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
 const access=await approvedAccess(db,viewer);if(access.status!==200)error(access.status===403?403:503,'Inbox tidak tersedia');
 const raw=url.searchParams.get('page')||'0',page=/^\d{1,4}$/.test(raw)?Number(raw):-1;
 if(page<0||page>2000)error(400,'Halaman tidak valid');
 const [result,unread]=await Promise.all([db.rpc('fam_dm_threads',{sid:school,page_offset:page*50}),db.rpc('fam_dm_unread',{sid:school})]);
 if(result.error||unread.error||!Array.isArray(result.data)||result.data.length>50)error(503,'Inbox belum dapat dimuat');
 const rows=result.data.filter(r=>uuid.test(String(r.peer))&&messageId(r.latest_id)&&typeof r.display_name==='string').map(r=>({peer:String(r.peer),display_name:String(r.display_name),latest_at:String(r.latest_at),unread:safeCount(r.unread)}));
 // A single batch if possible; no private signed URLs ever sent to browser.
 const media=await availableProfileMedia(db,rows.map(r=>r.peer+'/avatar'));
 return {threads:rows.map(r=>({...r,hasAvatar:media?media.has(r.peer+'/avatar'):undefined})),unread:safeCount(unread.data),page,more:rows.length===50};
};
