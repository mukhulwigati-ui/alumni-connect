import type {RequestHandler} from './$types';
import {fixtureConfig} from '#lib/server/preview-config.ts';
import {validKind} from '#lib/bulletin.ts';
import {uuid} from '#lib/server/write.ts';
const headers={'cache-control':'private, no-store, max-age=0','x-content-type-options':'nosniff','cross-origin-resource-policy':'same-origin','x-robots-tag':'noindex, nofollow, noarchive, nosnippet'};
const unavailable=(status=404)=>new Response(null,{status,headers});
export const HEAD:RequestHandler=()=>unavailable(405);
export const GET:RequestHandler=async({locals,params})=>{
 const config=fixtureConfig();
 if(!validKind(params.kind)||!uuid.test(params.id)||!uuid.test(params.version)||!config||!locals.supabase)return unavailable();
 try{
  const {data,error}=await locals.supabase.auth.getSession(),token=data.session?.access_token;
  if(error||!token||!/^\S+$/.test(token))return unavailable(401);
  const r=await fetch(new URL('/media/bulletin-photos/'+params.kind+'/'+params.id+'/'+params.version,config.url),{headers:{authorization:'Bearer '+token},cache:'no-store',redirect:'manual',signal:AbortSignal.timeout(8000)});
  if(!r.ok){await r.body?.cancel();return unavailable(r.status===503||r.status===429?503:r.status===401?401:404);}
  const mime=r.headers.get('content-type')||'',len=Number(r.headers.get('content-length'));
  if(!['image/jpeg','image/png','image/webp'].includes(mime)||!Number.isInteger(len)||len<1||len>2*1024*1024||!r.body){await r.body?.cancel();return unavailable();}
  const bytes=new Uint8Array(len),reader=r.body.getReader();let offset=0;
  try{while(true){const part=await reader.read();if(part.done)break;if(offset+part.value.byteLength>len){await reader.cancel();return unavailable();}bytes.set(part.value,offset);offset+=part.value.byteLength;}}finally{reader.releaseLock();}
  if(offset!==len)return unavailable();
  return new Response(bytes,{headers:{...headers,'content-type':mime,'content-length':String(len)}});
 }catch{return unavailable(503);}
};
