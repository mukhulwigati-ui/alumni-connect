import {fail,redirect} from '@sveltejs/kit';
import type {Actions,PageServerLoad} from './$types';
export const load:PageServerLoad=async({locals})=>({enabled:Boolean(locals.supabase),signedIn:Boolean(await locals.verifiedUser())});
export const actions:Actions={default:async({locals,request})=>{
 const db=locals.supabase;
 if(!db)return fail(503,{message:'Pratinjau belum aktif.'});
 if(await locals.verifiedUser())return fail(409,{message:'Keluar dari akun saat ini dahulu.'});
 const f=await request.formData(),token=String(f.get('token')||'');
 if(f.get('type')!=='signup'||!/^[A-Za-z0-9_-]{32,256}$/.test(token))return fail(400,{message:'Tautan tidak valid atau kedaluwarsa.'});
 try{
  const {data,error}=await db.auth.verifyOtp({token_hash:token,type:'signup'});
  if(error||!data.user||!data.session)return fail(400,{message:'Tautan tidak valid atau kedaluwarsa.'});
 }catch{return fail(503,{message:'Layanan belum tersedia. Coba lagi.'});}
 redirect(303,'/feed');
}};
