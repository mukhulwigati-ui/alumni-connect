import type { RequestHandler } from './$types';
import { fixtureConfig } from '#lib/server/preview-config.ts';

const photoId=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const maxBytes=2*1024*1024;
const safeTypes=new Set(['image/jpeg','image/png','image/webp']);
const headers={'cache-control':'private, no-store, max-age=0','x-content-type-options':'nosniff','cross-origin-resource-policy':'same-origin','x-robots-tag':'noindex, nofollow, noarchive, nosnippet'};
const unavailable=(status=404)=>new Response(null,{status,headers});
export const HEAD:RequestHandler=()=>unavailable(405);
export const GET:RequestHandler=async({locals,params})=>{
 // The preview can never contact a production or arbitrary media host.
 const config=fixtureConfig();
 if(!photoId.test(params.id)||!config||!locals.supabase)return unavailable();
 // Treat the cookie/session purely as an untrusted bearer transport. Never
 // authorize based on its claims. The unchanged Worker independently verifies
 // identity, RLS-visible post and atomic media quota before accessing R2.
 // No redundant auth request here: each private photo already checks auth at Worker.
 try{
  const {data,error}=await locals.supabase.auth.getSession();
  const token=data.session?.access_token;
  if(error||!token||!/^\S+$/.test(token))return unavailable(401);
  const response=await fetch(new URL('/media/photos/'+params.id,config.url),{
   headers:{authorization:'Bearer '+token},redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000)
  });
  if(!response.ok){await response.body?.cancel();return unavailable(response.status===503||response.status===429?503:response.status===401?401:404);}
  const mime=response.headers.get('content-type')||'';
  const length=Number(response.headers.get('content-length'));
  if(!safeTypes.has(mime)||!Number.isInteger(length)||length<1||length>maxBytes||!response.body){await response.body?.cancel();return unavailable();}
  const bytes=new Uint8Array(length);let offset=0;
  const reader=response.body.getReader();
  try{
   while(true){const {done,value}=await reader.read();if(done)break;if(offset+value.byteLength>length){await reader.cancel();return unavailable();}bytes.set(value,offset);offset+=value.byteLength;}
  }finally{reader.releaseLock();}
  if(offset!==length)return unavailable();
  return new Response(bytes,{headers:{...headers,'content-type':mime,'content-length':String(bytes.length)}});
 }catch{return unavailable(503);}
};
