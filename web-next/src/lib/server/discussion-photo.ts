import type {SupabaseClient,User} from '@supabase/supabase-js';
import {fixtureConfig} from '#lib/server/preview-config.ts';
import {school} from '#lib/server/feed.ts';
import {canWrite,uuid} from '#lib/server/write.ts';
export type PhotoKind='post'|'comment';
const urls={post:'/media/photos/',comment:'/media/comment-photos/'};
export const maxPhotoBytes=400*1024;
export const photoHeaders={'cache-control':'private, no-store, max-age=0','x-content-type-options':'nosniff','cross-origin-resource-policy':'same-origin','x-robots-tag':'noindex, nofollow, noarchive, nosnippet'};
const reply=(status:number)=>new Response(null,{status,headers:photoHeaders});
export const unavailablePhoto=reply;
export function photoFromForm(f:FormData):File|null|false{
 const file=f.get('photo');
 if(file==null||file instanceof File&&file.size===0)return null;
 if(!(file instanceof File)||file.type!=='image/webp'||file.size<30||file.size>maxPhotoBytes)return false;
 return file;
}
export async function checkPhotoQuota(db:SupabaseClient){
 const r=await db.rpc('fam_media_quota_mode',{writing:true});
 return !r.error&&typeof r.data==='number'&&Number.isInteger(r.data)&&r.data>=0&&r.data<3;
}
export async function uploadDiscussionPhoto(db:SupabaseClient,kind:PhotoKind,id:string,blob:Blob){
 const config=fixtureConfig();if(!config||!uuid.test(id))return 404;
 if(blob.type!=='image/webp'||blob.size<30||blob.size>maxPhotoBytes)return 415;
 try{
  const {data,error}=await db.auth.getSession(),token=data.session?.access_token;
  if(error||!token||!/^\S+$/.test(token))return 401;
  const r=await fetch(new URL(urls[kind]+id,config.url),{method:'PUT',headers:{authorization:'Bearer '+token,'content-type':'image/webp'},body:blob,redirect:'manual',signal:AbortSignal.timeout(10000)});
  await r.body?.cancel();return [200,201,400,401,403,404,409,413,415,429,503].includes(r.status)?r.status:503;
 }catch{return 503;}
}
export async function readDiscussionPhoto(db:SupabaseClient|null,kind:PhotoKind,id:string){
 const config=fixtureConfig();if(!config||!uuid.test(id)||!db)return reply(404);
 try{
  // Upstream Worker verifies identity, RLS and quota, not cookie claims.
  const {data,error}=await db.auth.getSession(),token=data.session?.access_token;
  if(error||!token||!/^\S+$/.test(token))return reply(401);
  const response=await fetch(new URL(urls[kind]+id,config.url),{headers:{authorization:'Bearer '+token},redirect:'manual',cache:'no-store',signal:AbortSignal.timeout(8000)});
  if(!response.ok){await response.body?.cancel();return reply(response.status===503||response.status===429?503:response.status===401?401:404);}
  const mime=response.headers.get('content-type')||'',length=Number(response.headers.get('content-length'));
  if(!['image/jpeg','image/png','image/webp'].includes(mime)||!Number.isInteger(length)||length<1||length>2*1024*1024||!response.body){await response.body?.cancel();return reply(404);}
  const bytes=new Uint8Array(length),reader=response.body.getReader();let offset=0;
  try{while(true){const part=await reader.read();if(part.done)break;if(offset+part.value.byteLength>length){await reader.cancel();return reply(404);}bytes.set(part.value,offset);offset+=part.value.byteLength;}}finally{reader.releaseLock();}
  if(offset!==length)return reply(404);
  return new Response(bytes,{headers:{...photoHeaders,'content-type':mime,'content-length':String(length)}});
 }catch{return reply(503);}
}
export async function handleDiscussionUpload(db:SupabaseClient|null,user:User|null,kind:PhotoKind,id:string,url:URL,request:Request){
 if(request.headers.get('origin')!==url.origin)return reply(403);
 if(!db||!user)return reply(401);if(!uuid.test(id))return reply(404);
 if(request.headers.get('content-type')!=='image/webp')return reply(415);
 if(Number(request.headers.get('content-length'))>maxPhotoBytes)return reply(413);
 const access=await canWrite(db,user,false);if(access.status!==200)return reply(access.status);
 if(!await checkPhotoQuota(db))return reply(503);
 if(kind==='post'){
  const found=await db.from('posts').select('id,author_id,is_repost').eq('id',id).eq('school_id',school).maybeSingle();if(found.error||!found.data)return reply(404);
  if(found.data.author_id!==user.id||found.data.is_repost)return reply(403);
 }else{
  const found=await db.from('post_comments').select('id,author_id,post_id,body').eq('id',id).maybeSingle();if(found.error||!found.data)return reply(404);
  if(found.data.author_id!==user.id||found.data.body==='[Komentar dihapus oleh pengelola]')return reply(403);
  const post=await db.from('posts').select('id').eq('id',found.data.post_id).eq('school_id',school).maybeSingle();if(post.error||!post.data)return reply(404);
 }
 try{
  const reader=request.body?.getReader();if(!reader)return reply(400);
  const chunks:Uint8Array<ArrayBuffer>[]=[];let size=0;
  try{while(true){const part=await reader.read();if(part.done)break;size+=part.value.byteLength;if(size>maxPhotoBytes){await reader.cancel();return reply(413);}chunks.push(new Uint8Array(part.value));}}finally{reader.releaseLock();}
  const blob=new Blob(chunks,{type:'image/webp'});
  return reply(await uploadDiscussionPhoto(db,kind,id,blob));
 }catch{return reply(503);}
}
