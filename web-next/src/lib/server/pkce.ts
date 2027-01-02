import {createServerClient} from '@supabase/ssr';
import type {RequestEvent} from '@sveltejs/kit';
import {fixtureConfig} from '#lib/server/preview-config.ts';

const verifierCookie=/^fam-preview-auth-(?:code-verifier|flows-code-verifier|flow-[A-Za-z0-9_-]{8,64}-code-verifier)(?:\.\d+)?$/;
// Keep normal member cookies completely outside this client. SDK session
// writes are in request-local memory; only verifier deletion/index changes
// from the exchange phase reach the browser. Cleanup sign-out must not
// delete unrelated pending flows in another tab.
export async function completePkce(cookies:RequestEvent['cookies'],secure:boolean,code:string,flowId:string,kind:'signup'|'recovery',password:string){
 const config=fixtureConfig();
 if(!config)return {status:503,message:'Pratinjau belum aktif.'};
 const scratch=new Map(cookies.getAll().filter(c=>verifierCookie.test(c.name)).map(c=>[c.name,c.value]));
 let exchanging=true,verified=false;
 const client=createServerClient(config.url,config.key,{
  cookieOptions:{name:'fam-preview-auth',path:'/',httpOnly:true,sameSite:'lax',secure},
  cookies:{
   getAll:()=>[...scratch].map(([name,value])=>({name,value})),
   setAll:changes=>{
    for(const {name,value,options} of changes){
     if(!value||options.maxAge===0)scratch.delete(name);else scratch.set(name,value);
     if(exchanging&&verifierCookie.test(name))cookies.set(name,value,{...options,path:'/',httpOnly:true,sameSite:'lax',secure});
    }
   }
  }
 });
 let observedFlow:string|undefined;
 const {data:{subscription}}=client.auth.onAuthStateChange(event=>{if(exchanging&&(event==='SIGNED_IN'||event==='PASSWORD_RECOVERY'))observedFlow=event;});
 try{
  const {data,error}=await client.auth.exchangeCodeForSession(code,{flowId});
  exchanging=false;
  if(error||!data.user||!data.session)return {status:400,message:'Tautan tidak valid. Gunakan browser yang memulai permintaan atau minta tautan baru.'};
  verified=true;
  if(!data.user.email?.endsWith('@example.invalid'))return {status:403,message:'Gunakan akun pengujian sintetis saja.'};
  // The SDK's verifier carries the original recovery intent. Never issue
  // a member login from any PKCE exchange, even if the form was tampered.
  if(kind==='recovery'&&observedFlow!=='PASSWORD_RECOVERY'||kind==='signup'&&observedFlow!=='SIGNED_IN')return {status:400,message:'Jenis tautan tidak sesuai. Minta tautan baru.'};
  if(kind==='recovery'){
   const changed=await client.auth.updateUser({password});
   if(changed.error||changed.data.user?.id!==data.user.id)return {status:400,message:'Kata sandi belum berhasil disimpan. Minta tautan baru.'};
  }
  return {status:200,message:''};
 }catch{return {status:503,message:'Layanan belum tersedia. Minta tautan baru bila diperlukan.'};}
 finally{
  exchanging=false;
  if(verified)try{await client.auth.signOut({scope:'local'});}catch{}
  subscription.unsubscribe();
  scratch.clear();
 }
}
