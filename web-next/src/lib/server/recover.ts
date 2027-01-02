import {createClient} from '@supabase/supabase-js';
import {fixtureConfig} from '#lib/server/preview-config.ts';

// An invite/recovery token is not a normal website login. Keep the entire
// verified session inside this one server request; never write session cookies.
export async function completePassword(token:string,type:'invite'|'recovery',password:string){
 const config=fixtureConfig();
 if(!config)return {status:503,message:'Pratinjau belum aktif.'};
 const client=createClient(config.url,config.key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
 let verified=false;
 try{
  const result=await client.auth.verifyOtp({token_hash:token,type});
  if(result.error||!result.data.session||!result.data.user)return {status:400,message:'Tautan tidak valid atau kedaluwarsa.'};
  verified=true;
  if(!result.data.user.email?.endsWith('@example.invalid'))return {status:403,message:'Gunakan akun pengujian sintetis saja.'};
  const changed=await client.auth.updateUser({password});
  if(changed.error||changed.data.user?.id!==result.data.user.id)return {status:400,message:'Kata sandi belum berhasil disimpan. Minta tautan baru.'};
  return {status:200,message:''};
 }catch{return {status:503,message:'Layanan belum tersedia. Minta tautan baru bila diperlukan.'};}
 finally{
  // Only revoke the local, isolated recovery session, not other devices.
  // Auth access tokens are never returned, even if remote sign-out fails.
  if(verified)try{await client.auth.signOut({scope:'local'});}catch{}
 }
}
