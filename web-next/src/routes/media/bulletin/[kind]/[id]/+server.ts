import type {RequestHandler} from './$types';
import {fixtureConfig} from '#lib/server/preview-config.ts';
import {entryTable,validKind} from '#lib/bulletin.ts';
import {uuid,canWrite} from '#lib/server/write.ts';
import {school} from '#lib/server/feed.ts';
import {adminAccess,canAdmin} from '#lib/server/management.ts';
const respond=(status:number)=>new Response(null,{status});
const max=2*1024*1024;
export const PUT:RequestHandler=async({locals,params,url,request})=>{
 const config=fixtureConfig(),db=locals.supabase;
 if(!config||!db||!validKind(params.kind)||!uuid.test(params.id))return respond(404);
 if(request.headers.get('origin')!==url.origin)return respond(403);
 const previous=url.searchParams.get('previous');
 if(previous===null||previous!==''&&!uuid.test(previous)||request.headers.get('content-type')!=='image/webp')return respond(400);
 if(Number(request.headers.get('content-length'))>max)return respond(413);
 const user=await locals.verifiedUser();if(!user)return respond(401);
 const gate=await adminAccess(db,user);if(!gate.role||!canAdmin(gate.role))return respond(403);
 const access=await canWrite(db,user,false);if(access.status!==200)return respond(access.status);
 const row=await db.from(entryTable(params.kind)).select('id,photo_key').eq('school_id',school).eq('id',params.id).maybeSingle();
 if(row.error||!row.data)return respond(404);
 if(row.data.photo_key!==(previous||null))return respond(409);
 const media=await db.rpc('fam_media_quota_mode',{writing:true});
 if(media.error||typeof media.data!=='number'||media.data>=3)return respond(503);
 try{
  const {data,error}=await db.auth.getSession(),token=data.session?.access_token;
  if(error||!token||!/^\S+$/.test(token))return respond(401);
  const reader=request.body?.getReader();if(!reader)return respond(400);
  const chunks:Uint8Array[]=[];let size=0;
  try{while(true){const part=await reader.read();if(part.done)break;size+=part.value.byteLength;if(size>max){await reader.cancel();return respond(413);}chunks.push(part.value);}}finally{reader.releaseLock();}
  if(size<30)return respond(415);
  const bytes=new Uint8Array(size);let offset=0;for(const part of chunks){bytes.set(part,offset);offset+=part.length;}
  const up=new URL('/media/bulletin-photos/'+params.kind+'/'+params.id,config.url);up.searchParams.set('previous',previous);
  const r=await fetch(up,{method:'PUT',headers:{authorization:'Bearer '+token,'content-type':'image/webp'},body:bytes,redirect:'manual',signal:AbortSignal.timeout(10000)});
  await r.body?.cancel();
  return respond(r.status===201?201:[400,401,403,404,409,413,415,429,503].includes(r.status)?r.status:503);
 }catch{return respond(503);}
};
