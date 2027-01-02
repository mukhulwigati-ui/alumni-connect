import {json} from '@sveltejs/kit';
import type {RequestHandler} from './$types';
import {approvedAccess} from '#lib/server/members.ts';
import {school} from '#lib/server/feed.ts';
import {mentionSearchTerm,validMentionHandle} from '#lib/mention.ts';
export const GET:RequestHandler=async({locals,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;
 if(!user||!db)return json({error:'Masuk terlebih dahulu'},{status:401});
 const term=mentionSearchTerm(url.searchParams.get('q')||'');
 if(!term||url.searchParams.getAll('q').length!==1)return json({error:'Masukkan minimal dua karakter nama atau username.'},{status:400});
 const access=await approvedAccess(db,user);
 if(access.status!==200)return json({error:'Pencarian tidak tersedia'},{status:access.status});
 if(access.quota>=3)return json({error:'Pencarian sementara dibatasi untuk menjaga kuota.'},{status:429});
 const r=await db.rpc('fam_web_mention_search',{sid:school,query_text:term});
 if(r.error||!Array.isArray(r.data)||r.data.length>20)return json({error:'Pencarian belum berhasil'},{status:503});
 return json({rows:r.data.filter(n=>validMentionHandle(n.mention_handle)&&typeof n.display_name==='string').map(n=>({name:n.display_name.slice(0,100),handle:n.mention_handle}))});
};
