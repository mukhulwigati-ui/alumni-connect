import {json} from '@sveltejs/kit';
import type {RequestHandler} from '@sveltejs/kit';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
import {count} from '#lib/server/interactions.ts';
export function impressionHandler(kind:'post'|'comment'):RequestHandler{return async({locals,request,url})=>{
 if(request.headers.get('origin')!==url.origin||request.headers.get('content-type')!=='application/json')return json({}, {status:403});
 const user=await locals.verifiedUser(),db=locals.supabase;
 if(!user||!db)return json({}, {status:401});
 const length=Number(request.headers.get('content-length')||0);
 if(length>1800)return json({}, {status:413});
 // Bound even a chunked request: cancel rather than consuming arbitrary JSON.
 const reader=request.body?.getReader();if(!reader)return json({}, {status:400});
 let raw='',size=0;const decoder=new TextDecoder();
 while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>1800){await reader.cancel();return json({}, {status:413});}raw+=decoder.decode(value,{stream:true});}
 raw+=decoder.decode();
 let ids:unknown;try{ids=JSON.parse(raw).ids;}catch{return json({}, {status:400});}
 if(!Array.isArray(ids)||ids.length<1||ids.length>20||ids.some(id=>typeof id!=='string'||!uuid.test(id)))return json({}, {status:400});
 const unique=[...new Set<string>(ids)];
 const r=await db.rpc(kind==='post'?'fam_web_record_views':'fam_web_record_comment_views',{sid:school,ids:unique});
 if(r.error||!Array.isArray(r.data)||r.data.length>unique.length)return json({}, {status:503});
 return json({rows:r.data.filter(row=>unique.includes(kind==='post'?row.post_id:row.comment_id)).map(row=>({id:kind==='post'?row.post_id:row.comment_id,views:count(row.view_count)}))});
};}
