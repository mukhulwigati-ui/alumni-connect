import {error,fail,redirect} from '@sveltejs/kit';
import type {Actions,PageServerLoad} from './$types';
import {createClient} from '@supabase/supabase-js';
import {fixtureConfig} from '#lib/server/preview-config.ts';
import {approvedAccess} from '#lib/server/members.ts';
import {uuid} from '#lib/server/write.ts';

export const load:PageServerLoad=async({locals,params})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;
 if(!user||!db)redirect(303,'/');
 if(!uuid.test(params.id)||params.id!==user.id)error(404,'Pengaturan akun tidak tersedia');
 const access=await approvedAccess(db,user);
 if(access.status!==200)error(access.status===403?404:503,'Pengaturan akun tidak tersedia');
 return {profileId:user.id};
};
export const actions:Actions={
 default:async({locals,params,request,url})=>{
  const config=fixtureConfig();
  const user=await locals.verifiedUser(),db=locals.supabase;
  if(!user||!db)redirect(303,'/');
  if(!uuid.test(params.id)||params.id!==user.id)return fail(404,{message:'Pengaturan akun tidak tersedia'});
  if(!config||!user.email?.endsWith('@example.invalid'))return fail(403,{message:'Gunakan akun pengujian sintetis saja.'});
  if(request.headers.get('origin')!==url.origin)return fail(403,{message:'Permintaan tidak diizinkan.'});
  const access=await approvedAccess(db,user);
  if(access.status!==200)return fail(access.status===403?404:503,{message:'Pengaturan akun tidak tersedia'});
  let fields:FormData;
  try{fields=await request.formData();}catch{return fail(400,{message:'Permintaan tidak valid.'});}
  if([...fields.keys()].some(k=>!['current','password','confirmation'].includes(k))||['current','password','confirmation'].some(k=>fields.getAll(k).length!==1))return fail(400,{message:'Permintaan tidak valid.'});
  const current=fields.get('current'),password=fields.get('password'),confirmation=fields.get('confirmation');
  if(typeof current!=='string'||typeof password!=='string'||typeof confirmation!=='string'||current.length<1||current.length>512||password.length<10||password.length>128||password!==confirmation||current===password)
   return fail(400,{message:'Gunakan kata sandi baru yang berbeda, minimal 10 karakter, dan ulangi dengan tepat.'});
  // A fresh, request-local password login proves the current password and
  // recent authentication without replacing the ordinary browser session.
  const fresh=createClient(config.url,config.key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
  let sessionCreated=false;
  try{
   const signed=await fresh.auth.signInWithPassword({email:user.email,password:current});
   sessionCreated=!!signed.data.session;
   if(signed.error||!sessionCreated||signed.data.user?.id!==user.id||signed.data.user.email!==user.email)
    return fail(400,{message:'Kata sandi saat ini tidak sesuai, atau sesi perlu diperbarui.'});
   // Recheck the original real identity immediately before the provider update.
   const live=await db.auth.getUser();
   if(live.error||live.data.user?.id!==user.id||live.data.user.email!==user.email)
    return fail(403,{message:'Sesi berubah. Masuk kembali sebelum mengubah kata sandi.'});
   const changed=await fresh.auth.updateUser({password,current_password:current});
   if(changed.error||changed.data.user?.id!==user.id)
    return fail(400,{message:'Kata sandi belum berhasil diubah. Masuk kembali dan coba lagi.'});
   return {message:'Kata sandi berhasil diubah.',success:true};
  }catch{return fail(503,{message:'Perubahan kata sandi belum terkonfirmasi. Periksa dengan masuk kembali.'});}
  finally{if(sessionCreated)try{await fresh.auth.signOut({scope:'local'});}catch{}}
 }
};
