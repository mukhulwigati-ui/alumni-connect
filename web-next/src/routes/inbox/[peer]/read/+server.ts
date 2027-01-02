import type {RequestHandler} from './$types';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
import {messageId} from '#lib/server/inbox.ts';
import {approvedAccess} from '#lib/server/members.ts';
const response=(status:number)=>new Response(null,{status,headers:{'cache-control':'private, no-store','x-robots-tag':'noindex, nofollow'}});
export const POST:RequestHandler=async({locals,params,request,url})=>{
 // Read acknowledgement is a mutation. Do not mutate on GET or prefetch.
 if(request.headers.get('origin')!==url.origin)return response(403);
 const viewer=await locals.verifiedUser(),db=locals.supabase;
 if(!viewer||!db)return response(401);
 if(!uuid.test(params.peer)||params.peer===viewer.id)return response(404);
 const access=await approvedAccess(db,viewer);if(access.status!==200)return response(access.status===403?404:503);
 let f:FormData;try{f=await request.formData();}catch{return response(400);}
 const through=messageId(f.get('through'));if(!through)return response(400);
 const result=await db.rpc('fam_dm_mark_read',{sid:school,peer:params.peer,through_id:through});
 return response(result.error?(result.error.code==='42501'?404:400):204);
};
