import {redirect,fail,error} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {loadFeed,feedParams,school} from '#lib/server/feed.ts';
import {photoFromForm,checkPhotoQuota,uploadDiscussionPhoto} from '#lib/server/discussion-photo.ts';
import {parsePoll,votePoll,setReaction} from '#lib/server/interactions.ts';
import {canWrite,createTextPost,validOperation} from '#lib/server/write.ts';
export const load: PageServerLoad = async ({locals,url}) => {
 const user = await locals.verifiedUser();
 if (!user || !locals.supabase) redirect(303,'/');
 const params=feedParams(url);if(!params)error(400,'Halaman atau pencarian tidak valid.');
 try { return {...await loadFeed(locals.supabase,user,params),operation:crypto.randomUUID()}; }
 catch { return {state:'unavailable' as const,operation:crypto.randomUUID()}; }
};
export const actions:Actions={
 apply:async({locals,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData();
  const name=String(f.get('name')||'').trim(),yr=String(f.get('year')||'').trim(),co=String(f.get('cohort')||'').trim(),city=String(f.get('city')||'').trim(),profession=String(f.get('profession')||'').trim();
  if(name.length<2||name.length>80||city.length>100||profession.length>100||yr&&(!/^\d{4}$/.test(yr)||+yr<1900||+yr>2100)||co&&(!/^\d{1,3}$/.test(co)||+co<1||+co>999))return fail(400,{message:'Periksa nama, angkatan dan tahun kelulusan.'});
  const [quota,existing]=await Promise.all([db.rpc('fam_quota_mode'),db.from('memberships').select('status').eq('user_id',user.id).eq('school_id',school).maybeSingle()]);
  if(quota.error||typeof quota.data!=='number'||quota.data>=3||existing.error)return fail(503,{message:'Pengajuan sementara belum tersedia.'});
  if(existing.data)return fail(409,{message:'Keanggotaan sudah tercatat.'});
  const claim=await db.rpc('fam_claim_imported_alumni');
  if(claim.error)return fail(503,{message:'Pengajuan sementara belum tersedia.'});
  if(claim.data===true)redirect(303,'/feed');
  const result=await db.from('memberships').insert({school_id:school,user_id:user.id,display_name:name,graduation_year:yr?+yr:null,cohort_number:co?+co:null,city,profession});
  if(result.error)return fail(409,{message:'Pengajuan belum dapat disimpan. Periksa kembali status keanggotaan.'});
  redirect(303,'/feed');
 },
 react:async({locals,request,url})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),id=String(f.get('postId')||''),r=await setReaction(db,user,id,String(f.get('kind')||''),String(f.get('desired')||''));
  if(r.status!==200)return fail(r.status,{voteError:r.message});
  const params=feedParams(url),query=new URLSearchParams();
  if(params){query.set('mode',params.mode);if(params.term)query.set('q',params.term);if(params.before&&params.key){query.set('before',params.before);query.set('key',params.key);}}
  redirect(303,'/feed?'+query+'#post-'+id);
 },

 vote:async({locals,request,url})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),id=String(f.get('postId')||''),r=await votePoll(db,user,id,Number(f.get('choice')));
  if(r.status!==200)return fail(r.status,{voteError:r.message});
  const params=feedParams(url),query=new URLSearchParams();
  if(params){query.set('mode',params.mode);if(params.term)query.set('q',params.term);if(params.before&&params.key){query.set('before',params.before);query.set('key',params.key);}}
  redirect(303,'/feed?'+query+'#post-'+id);
 },

 publish:async({locals,request})=>{
  const user=await locals.verifiedUser();const db=locals.supabase;
  if(!user||!db)redirect(303,'/');
  let f:FormData;
  try{f=await request.formData();}catch{return fail(400,{message:'Formulir tidak valid.'});}
  const photo=photoFromForm(f);if(photo===false)return fail(400,{message:'Pilih foto WebP yang valid (maksimal 400 KB).'});
  const text=String(f.get('body')||'').trim(),body=text||(photo?'Foto':''),operation=String(f.get('operation')||''),isPublic=f.get('audience')==='public';
  const poll=parsePoll(f),pollDraft=[1,2,3,4].map(i=>String(f.get('option'+i)||''));
  const draft={body:text,operation,isPublic,pollOptions:pollDraft,pollHours:String(f.get('pollHours')||24)};
  if(poll===false||poll&&!text)return fail(400,{message:'Isi pertanyaan dan 2–4 pilihan polling yang berbeda.',draft});
  if(!validOperation(operation)||!body||body.length>2000||!['private','public'].includes(String(f.get('audience')))||body.startsWith('[UMKM FAM]'))return fail(400,{message:'Isi postingan tidak valid (maksimal 2.000 karakter).',draft});
  if(isPublic&&f.get('publicConsent')!=='yes')return fail(400,{message:'Konfirmasi izin publikasi terlebih dahulu.',draft});
  try{
   const access=await canWrite(db,user,f.get('terms')==='yes');
   if(access.status!==200)return fail(access.status,{message:access.error,draft,needsTerms:access.needsTerms||false});
   if(photo&&!await checkPhotoQuota(db))return fail(429,{message:'Pengiriman foto dibatasi sementara.',draft});
   const result=await createTextPost(db,user,{operation,body,isPublic,poll});
   if(!result.id)return fail(result.status||503,{message:result.error,draft});
   if(photo){
    const status=await uploadDiscussionPhoto(db,'post',result.id,photo);
    if(status!==200&&status!==201)return fail(status===409?409:503,{message:'Teks tersimpan. Periksa foto atau unggah kembali pada postingan yang sama.',draft,existingId:result.id});
   }
  }catch{return fail(503,{message:'Belum dapat memastikan pengiriman. Coba lagi dengan draf yang sama.',draft});}
  redirect(303,'/feed');
 }
};
