import {redirect,fail,error} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {loadFeed,feedParams} from '#lib/server/feed.ts';
import {photoFromForm,checkPhotoQuota,uploadDiscussionPhoto} from '#lib/server/discussion-photo.ts';
import {canWrite,createTextPost,validOperation} from '#lib/server/write.ts';
export const load: PageServerLoad = async ({locals,url}) => {
 const user = await locals.verifiedUser();
 if (!user || !locals.supabase) redirect(303,'/');
 const params=feedParams(url);if(!params)error(400,'Halaman atau pencarian tidak valid.');
 try { return {...await loadFeed(locals.supabase,user,params),operation:crypto.randomUUID()}; }
 catch { return {state:'unavailable' as const,operation:crypto.randomUUID()}; }
};
export const actions:Actions={
 publish:async({locals,request})=>{
  const user=await locals.verifiedUser();const db=locals.supabase;
  if(!user||!db)redirect(303,'/');
  let f:FormData;
  try{f=await request.formData();}catch{return fail(400,{message:'Formulir tidak valid.'});}
  const photo=photoFromForm(f);if(photo===false)return fail(400,{message:'Pilih foto WebP yang valid (maksimal 400 KB).'});
  const text=String(f.get('body')||'').trim(),body=text||(photo?'Foto':''),operation=String(f.get('operation')||''),isPublic=f.get('audience')==='public';
  const draft={body:text,operation,isPublic};
  if(!validOperation(operation)||!body||body.length>2000||!['private','public'].includes(String(f.get('audience')))||body.startsWith('[UMKM FAM]'))return fail(400,{message:'Isi postingan tidak valid (maksimal 2.000 karakter).',draft});
  if(isPublic&&f.get('publicConsent')!=='yes')return fail(400,{message:'Konfirmasi izin publikasi terlebih dahulu.',draft});
  try{
   const access=await canWrite(db,user,f.get('terms')==='yes');
   if(access.status!==200)return fail(access.status,{message:access.error,draft,needsTerms:access.needsTerms||false});
   if(photo&&!await checkPhotoQuota(db))return fail(429,{message:'Pengiriman foto dibatasi sementara.',draft});
   const result=await createTextPost(db,user,{operation,body,isPublic});
   if(!result.id)return fail(result.status||503,{message:result.error,draft});
   if(photo){
    const status=await uploadDiscussionPhoto(db,'post',result.id,photo);
    if(status!==200&&status!==201)return fail(status===409?409:503,{message:'Teks tersimpan. Periksa foto atau unggah kembali pada postingan yang sama.',draft,existingId:result.id});
   }
  }catch{return fail(503,{message:'Belum dapat memastikan pengiriman. Coba lagi dengan draf yang sama.',draft});}
  redirect(303,'/feed');
 }
};
