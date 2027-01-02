import type {SupabaseClient,User} from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
import {approvedAccess} from '#lib/server/members.ts';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export type LinkedPost={kind:'post'|'status';value:string};
export function linkedPost(url:URL):LinkedPost|null{
 const p=url.searchParams,post=p.get('post'),status=p.get('status');
 if(p.has('post')&&p.has('status'))return null;
 if(p.getAll('post').length===1&&post&&uuid.test(post))return {kind:'post',value:post.toLowerCase()};
 if(p.getAll('status').length===1&&status&&/^[1-9][0-9]{0,18}$/.test(status)&&BigInt(status)<=9223372036854775807n)return {kind:'status',value:status};
 return null;
}
export async function memberDestination(db:SupabaseClient,user:User,target:LinkedPost|null){
 if(!target)return '/feed';
 const access=await approvedAccess(db,user);
 if(access.status!==200)return '/feed';
 const result=await db.from('posts').select('id').eq('school_id',school).eq(target.kind==='post'?'id':'status_id',target.value).maybeSingle();
 if(result.error||!result.data||!uuid.test(result.data.id))return '/feed';
 return '/app/post/'+result.data.id;
}
