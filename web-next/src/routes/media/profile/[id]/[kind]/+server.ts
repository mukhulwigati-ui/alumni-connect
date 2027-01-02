import type {RequestHandler} from './$types';
import {fixtureConfig} from '#lib/server/preview-config.ts';
import {uuid} from '#lib/server/write.ts';

const types=new Set(['image/jpeg','image/png','image/webp']);
const maxBytes=2*1024*1024;
const h={'cache-control':'private, no-store,max-age=0','x-content-type-options':'nosniff','cross-origin-resource-policy':'same-origin','x-robots-tag':'noindex,nofollow,noarchive,nosnippet'};
const deny=(status=404)=>new Response(null,{status,headers:h});
export const HEAD:RequestHandler=()=>deny(405);
export const GET:RequestHandler=async({locals,params})=>{
 const config=fixtureConfig();
 if(!config||!locals.supabase||!uuid.test(params.id)||!['avatar','banner'].includes(params.kind))return deny();
 try{
  // Cookie only transports token. The storage endpoint validates user and applies
  // the existing private bucket RLS including approved membership and block scope.
  const {data,error}=await locals.supabase.auth.getSession();
  const token=data.session?.access_token;
  if(error||!token||!/^\S+$/.test(token))return deny(401);
  const r=await fetch(new URL('/storage/v1/object/fam-avatars/'+params.id+'/'+params.kind,config.url),{headers:{authorization:'Bearer '+token,apikey:config.key},redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000)});
  if(!r.ok){await r.body?.cancel();return deny(r.status===401?401:r.status===503||r.status===429?503:404);}
  const type=r.headers.get('content-type')||'',length=Number(r.headers.get('content-length'));
  if(!types.has(type)||!Number.isInteger(length)||length<1||length>maxBytes||!r.body){await r.body?.cancel();return deny();}
  const bytes=new Uint8Array(length);let offset=0;const reader=r.body.getReader();
  try{while(true){const {done,value}=await reader.read();if(done)break;if(offset+value.byteLength>length){await reader.cancel();return deny();}bytes.set(value,offset);offset+=value.byteLength;}}finally{reader.releaseLock();}
  if(offset!==length)return deny();
  return new Response(bytes,{headers:{...h,'content-type':type,'content-length':String(length)}});
 }catch{return deny(503);}
};
