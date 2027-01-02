import {error,redirect,fail} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {approvedAccess} from '#lib/server/members.ts';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
export const load:PageServerLoad=async({locals,url})=>{
 const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
 const access=await approvedAccess(db,viewer);if(access.status!==200)error(access.status===403?403:503,'Preferensi tidak tersedia');
 const raw=url.searchParams.get('page')||'0',page=/^\d{1,3}$/.test(raw)?Number(raw):-1;
 if(page<0||page>333)error(400,'Halaman tidak valid');
 const r=await db.rpc('fam_member_preferences',{sid:school}).range(page*30,page*30+30);
 if(r.error||!Array.isArray(r.data)||r.data.length>31)error(503,'Preferensi belum dapat dimuat');
 return {page,more:r.data.length>30,preferences:r.data.slice(0,30).filter(p=>uuid.test(String(p.target_id))&&['block','mute'].includes(p.kind)).map(p=>({target_id:String(p.target_id),kind:String(p.kind),name:String(p.display_name)}))};
};
export const actions:Actions={remove:async({locals,request})=>{
 const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
 const access=await approvedAccess(db,viewer);if(access.status!==200)return fail(access.status,{message:'Preferensi tidak tersedia.'});
 const f=await request.formData(),target=String(f.get('target')||''),kind=String(f.get('kind')||'');
 if(!uuid.test(target)||target===viewer.id||!['block','mute'].includes(kind))return fail(400,{message:'Preferensi tidak valid.'});
 const r=await db.from('member_preferences').delete().eq('school_id',school).eq('user_id',viewer.id).eq('target_id',target).eq('kind',kind);
 if(r.error)return fail(503,{message:'Preferensi belum dapat diperbarui.'});
 redirect(303,'/inbox/preferences');
}};
