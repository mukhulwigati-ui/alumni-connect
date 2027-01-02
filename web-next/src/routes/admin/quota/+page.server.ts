import {error,fail,redirect} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import type {SupabaseClient} from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
import {projectQuota} from '#lib/quota-dashboard.ts';
// Do not gate this repair/diagnostic interface on community maintenance mode.
async function role(db:SupabaseClient){
 const r=await db.rpc('fam_management_role',{sid:school});
 if(r.error)error(503,'Hak akses belum dapat diperiksa.');
 if(!['super_admin','admin'].includes(r.data))error(403,'Akses kuota khusus pengelola.');
 return r.data as 'super_admin'|'admin';
}
export const load:PageServerLoad=async({locals})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
 const current=await role(db),r=await db.rpc('fam_quota_dashboard',{sid:school});
 if(r.error)error(r.error.code==='42501'?403:503,'Data kuota belum tersedia.');
 const dashboard=projectQuota(r.data);if(!dashboard)error(503,'Data kuota belum tersedia.');
 return {role:current,dashboard};
};
export const actions:Actions={
 override:async({locals,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  if(await role(db)!=='super_admin')return fail(403,{message:'Hanya Super Admin yang dapat mengatur pembatasan media.'});
  const f=await request.formData(),mode=String(f.get('mode')||''),reason=String(f.get('reason')||'').trim();
  if(!['0','2','3','4'].includes(mode)||reason.length<8||reason.length>240||f.get('confirm')!=='yes')return fail(400,{message:'Pilih pembatasan dan jelaskan alasan (8–240 karakter).'});
  const r=await db.rpc('fam_set_media_quota_override',{sid:school,requested_mode:Number(mode),reason});
  if(r.error)return fail(r.error.code==='42501'?403:503,{message:'Pembatasan belum tersimpan.'});
  redirect(303,'/admin/quota');
 }
};
