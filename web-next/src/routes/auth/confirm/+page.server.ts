import {fail,redirect} from '@sveltejs/kit';
import {completePkce} from '#lib/server/pkce.ts';
import {completePassword} from '#lib/server/recover.ts';
import type {Actions,PageServerLoad} from './$types';
export const load:PageServerLoad=async({locals})=>({enabled:Boolean(locals.supabase),signedIn:Boolean(await locals.verifiedUser())});
export const actions:Actions={default:async({locals,request,cookies,url})=>{
 const db=locals.supabase;
 if(!db)return fail(503,{message:'Pratinjau belum aktif.'});
 if(await locals.verifiedUser())return fail(409,{message:'Keluar dari akun saat ini dahulu.'});
 const f=await request.formData(),token=String(f.get('token')||'');
 const type=f.get('type');
 if(type==='pkce-signup'||type==='pkce-recovery'){
  const flowId=String(f.get('flowId')||''),password=String(f.get('password')||''),confirmation=String(f.get('confirmation')||'');
  if(!/^[A-Za-z0-9_-]{8,64}$/.test(flowId)||!/^[A-Za-z0-9_-]{16,256}$/.test(token))return fail(400,{message:'Tautan tidak valid atau kedaluwarsa.'});
  const kind=type==='pkce-recovery'?'recovery':'signup';
  if(kind==='recovery'&&(password.length<10||password.length>256||password!==confirmation))return fail(400,{message:'Kata sandi minimal 10 karakter dan kedua isian harus sama.'});
  const result=await completePkce(cookies,url.protocol==='https:',token,flowId,kind,password);
  if(result.status!==200)return fail(result.status,{message:result.message});
  redirect(303,kind==='recovery'?'/auth/done':'/auth/confirmed');
 }
 if(!['signup','invite','recovery'].includes(String(type))||!/^[A-Za-z0-9_-]{32,256}$/.test(token))return fail(400,{message:'Tautan tidak valid atau kedaluwarsa.'});
 if(type==='invite'||type==='recovery'){
  const password=String(f.get('password')||''),confirmation=String(f.get('confirmation')||'');
  if(password.length<10||password.length>256||password!==confirmation)return fail(400,{message:'Kata sandi minimal 10 karakter dan kedua isian harus sama.'});
  const result=await completePassword(token,type,password);
  if(result.status!==200)return fail(result.status,{message:result.message});
  redirect(303,'/auth/done');
 }
 try{
  const {data,error}=await db.auth.verifyOtp({token_hash:token,type:'signup'});
  if(error||!data.user||!data.session)return fail(400,{message:'Tautan tidak valid atau kedaluwarsa.'});
 }catch{return fail(503,{message:'Layanan belum tersedia. Coba lagi.'});}
 redirect(303,'/feed');
}};
