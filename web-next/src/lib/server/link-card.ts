import type {SupabaseClient,User} from '@supabase/supabase-js';
import {fixtureConfig} from '#lib/server/preview-config.ts';
import {approvedAccess} from '#lib/server/members.ts';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
import {publicPreviewTarget,likelyCard} from '#lib/linked-text.ts';
import {validRaster} from '#lib/server/raster.ts';

const maxResponse=530000,maxImage=384*1024;
async function eligible(db:SupabaseClient,id:string){
 const r=await db.from('posts').select('id,body,is_public,photo_attached,is_repost').eq('school_id',school).eq('id',id).maybeSingle();
 if(r.error||!r.data||r.data.is_public!==true||r.data.photo_attached||r.data.is_repost||typeof r.data.body!=='string')return null;
 const target=likelyCard(r.data.body)?publicPreviewTarget(r.data.body):null;
 return target?{body:r.data.body,target}:null;
}
export function sanitizeCard(value:unknown,target:URL){
 if(!value||typeof value!=='object')return null;
 const v=value as Record<string,unknown>;
 if(v.url!==target.href||v.host!==target.hostname||typeof v.title!=='string'||!v.title.trim()||v.title.length>320||/[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]/.test(v.title))return null;
 let image:string|null=null;
 if(typeof v.image==='string'&&v.image.length<=Math.ceil(maxImage*4/3)+4&&/^[A-Za-z0-9+/]+={0,2}$/.test(v.image)){
  try{
   const bytes=Uint8Array.from(atob(v.image),c=>c.charCodeAt(0));
   if(bytes.length<=maxImage)for(const type of ['image/jpeg','image/png','image/webp'])if(validRaster(bytes,type)){image='data:'+type+';base64,'+v.image;break;}
  }catch{}
 }
 return {url:target.href,host:target.hostname,title:v.title.trim(),image};
}
export async function readLinkCard(db:SupabaseClient,user:User,id:string){
 const config=fixtureConfig();if(!config||!uuid.test(id))return {status:404};
 const access=await approvedAccess(db,user);
 if(access.status!==200)return {status:access.status};
 if(access.quota>=3)return {status:429};
 const [before,quota]=await Promise.all([eligible(db,id),db.rpc('fam_media_quota_mode',{writing:false})]);
 if(!before)return {status:404};
 if(quota.error||quota.data!==0)return {status:429};
 try{
  // Only the fixed configured Worker endpoint, UUID, no viewer credentials
  // or arbitrary URLs. The Worker revalidates public visibility per request.
  const r=await fetch(new URL('/link-preview/'+id,config.url),{headers:{accept:'application/json'},redirect:'manual',cache:'no-store',signal:AbortSignal.timeout(8000)});
  if(!r.ok||!r.body||!/^application\/json(?:;|$)/i.test(r.headers.get('content-type')||'')||Number(r.headers.get('content-length'))>maxResponse){await r.body?.cancel();return {status:404};}
  const reader=r.body.getReader();let size=0;const chunks:Uint8Array[]=[];
  try{for(;;){const part=await reader.read();if(part.done)break;size+=part.value.length;if(size>maxResponse){await reader.cancel();return {status:404};}chunks.push(part.value);}}finally{reader.releaseLock();}
  const bytes=new Uint8Array(size);let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}
  const card=sanitizeCard(JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes)),before.target);
  if(!card)return {status:404};
  // Recheck member-visible post after the potentially long Worker request.
  // A deleted/revoked/edited/blocked post cannot return a stale card.
  const after=await eligible(db,id);
  if(!after||after.body!==before.body||after.target.href!==before.target.href)return {status:404};
  return {status:200,card};
 }catch{return {status:503};}
}
