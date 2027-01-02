import type {RequestHandler} from './$types';
import {fixtureConfig} from '#lib/server/preview-config.ts';
import {profilePhotoLimits,webpDimensions} from '#lib/server/profile-photo.ts';
import {uuid,canWrite} from '#lib/server/write.ts';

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
  const r=await fetch(new URL('/storage/v1/object/fam-avatars/'+params.id+'/'+params.kind,config.url),{headers:{authorization:'Bearer '+token,apikey:config.key},redirect:'manual',cache:'no-store',signal:AbortSignal.timeout(8000)});
  if(!r.ok){await r.body?.cancel();return deny(r.status===401?401:r.status===503||r.status===429?503:404);}
  const type=r.headers.get('content-type')||'',length=Number(r.headers.get('content-length'));
  if(!types.has(type)||!Number.isInteger(length)||length<1||length>maxBytes||!r.body){await r.body?.cancel();return deny();}
  const bytes=new Uint8Array(length);let offset=0;const reader=r.body.getReader();
  try{while(true){const {done,value}=await reader.read();if(done)break;if(offset+value.byteLength>length){await reader.cancel();return deny();}bytes.set(value,offset);offset+=value.byteLength;}}finally{reader.releaseLock();}
  if(offset!==length)return deny();
  return new Response(bytes,{headers:{...h,'content-type':type,'content-length':String(length)}});
 }catch{return deny(503);}
};

export const PUT:RequestHandler=async({locals,params,request,url})=>{
 const config=fixtureConfig(),db=locals.supabase;
 if(!config||!db||!uuid.test(params.id)||!['avatar','banner'].includes(params.kind))return deny();
 // Raw PUT is not a native form, so check the same-origin boundary explicitly.
 if(request.headers.get('origin')!==url.origin)return deny(403);
 const user=await locals.verifiedUser();if(!user)return deny(401);
 if(user.id!==params.id)return deny(403);
 const kind=params.kind as 'avatar'|'banner',limit=profilePhotoLimits[kind];
 if(request.headers.get('content-type')!=='image/webp')return deny(415);
 if(Number(request.headers.get('content-length'))>limit.maxBytes)return deny(413);
 const access=await canWrite(db,user,url.searchParams.get('terms')==='yes');
 if(access.status!==200)return deny(access.status);
 try{
  const reader=request.body?.getReader();if(!reader)return deny(400);
  const chunks:Uint8Array[]=[];let size=0;
  try{while(true){const part=await reader.read();if(part.done)break;size+=part.value.byteLength;if(size>limit.maxBytes){await reader.cancel();return deny(413);}chunks.push(part.value);}}finally{reader.releaseLock();}
  const bytes=new Uint8Array(size);let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}
  const dim=webpDimensions(bytes);
  if(!dim||dim.width>limit.maxWidth||dim.height>limit.maxHeight)return deny(415);
  // Fixed caller-owned path, no service role and no client-supplied file names.
  // Existing restrictive Storage quota policy runs at the mutation itself.
  const result=await db.storage.from('fam-avatars').upload(user.id+'/'+kind,bytes,{upsert:true,contentType:'image/webp',cacheControl:kind==='avatar'?'60':'0'});
  if(result.error)return deny(409);
  if(result.data.path!==user.id+'/'+kind)return deny(503);
  return deny(204);
 }catch{return deny(503);}
};
