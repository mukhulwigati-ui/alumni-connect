import type {SupabaseClient,User} from '@supabase/supabase-js';
import {approvedAccess} from '#lib/server/members.ts';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';

export async function setMemberPreference(db:SupabaseClient,user:User,target:string,kind:string,confirmed:boolean){
 if(!uuid.test(target)||target===user.id||!['block','mute'].includes(kind)||!confirmed)return {status:400,message:'Konfirmasi tindakan yang valid terlebih dahulu.'};
 const access=await approvedAccess(db,user);if(access.status!==200)return {status:access.status,message:'Preferensi tidak tersedia.'};
 // Safety controls remain user-initiated at quota mode 3, as in the native
 // application; mode 4 is unavailable. Check caller's own record first
 // so replay of a successful block does not need the now-hidden target.
 const existing=await db.from('member_preferences').select('kind').eq('school_id',school).eq('user_id',user.id).eq('target_id',target).eq('kind',kind).maybeSingle();
 if(existing.error)return {status:503,message:'Preferensi belum dapat diperiksa.'};
 if(existing.data)return {status:200,message:''};
 const r=await db.from('member_preferences').insert({school_id:school,target_id:target,kind});
 if(r.error&&r.error.code!=='23505')return {status:r.error.code==='42501'?403:503,message:'Preferensi tidak dapat disimpan.'};
 return {status:200,message:''};
}
export async function reportMemberProfile(db:SupabaseClient,user:User,target:string,reason:string,confirmed:boolean){
 const why=reason.trim();
 if(!uuid.test(target)||target===user.id||!confirmed||why.length<8||why.length>500)return {status:400,message:'Konfirmasi dan isi alasan laporan (8–500 karakter).'};
 const access=await approvedAccess(db,user);if(access.status!==200)return {status:access.status,message:'Laporan tidak tersedia.'};
 // The original scoped RPC serializes duplicate/rate checks; do not expose
 // reporter identity, report queue or administrator privileges to the client.
 const r=await db.rpc('fam_report_profile',{sid:school,target,why});
 if(r.error)return {status:r.error.code==='42501'?403:r.error.code==='22023'?429:503,message:'Laporan belum dapat dikirim.'};
 return {status:200,message:'Laporan profil diterima untuk ditinjau pengelola.'};
}
