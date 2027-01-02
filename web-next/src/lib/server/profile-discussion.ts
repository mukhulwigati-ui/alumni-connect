import type {SupabaseClient,User} from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
import {count} from '#lib/server/interactions.ts';
import {uuid} from '#lib/server/write.ts';
export async function profileDiscussion(db:SupabaseClient,user:User,profileId:string,id:string,before:string|null,key:string|null){
 if(!uuid.test(id)||Boolean(before)!==Boolean(key)||key&&!uuid.test(key)||before&&(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(before)||!Number.isFinite(Date.parse(before))))return {status:400 as const};
 const post=await db.from('posts').select('id,body,author_id,view_count').eq('school_id',school).eq('author_id',profileId).eq('id',id).maybeSingle();
 if(post.error)return {status:503 as const};if(!post.data)return {status:404 as const};
 let q=db.from('post_comments').select('id,parent_id,author_id,body,created_at,photo_attached,view_count').eq('post_id',id);
 if(before&&key)q=q.lte('created_at',before).or('created_at.lt.'+before+',and(created_at.eq.'+before+',id.lt.'+key+')');
 const rows=await q.order('created_at',{ascending:false}).order('id',{ascending:false}).limit(30);
 if(rows.error||rows.data.length>30)return {status:503 as const};
 const ids=[...new Set(rows.data.map(r=>r.author_id))];
 const names=ids.length?await db.from('memberships').select('user_id,display_name').eq('school_id',school).eq('status','approved').in('user_id',ids):{data:[],error:null};
 if(names.error)return {status:503 as const};
 const labels=new Map(names.data?.map(r=>[r.user_id,r.display_name])),last=rows.data.at(-1);
 const comments=rows.data.map(r=>({id:String(r.id),views:count(r.view_count),parent_id:r.parent_id as string|null,body:String(r.body),author:String(labels.get(r.author_id)||'Alumni'),own:r.author_id===user.id,created_at:new Date(r.created_at).toISOString(),photo_attached:r.photo_attached===true}));
 return {status:200 as const,id,views:count(post.data.view_count),body:String(post.data.body),comments,op:crypto.randomUUID(),replyOps:Object.fromEntries(comments.map(r=>[r.id,crypto.randomUUID()])),more:rows.data.length===30&&last?{before:new Date(last.created_at).toISOString(),key:String(last.id)}:null};
}
export type ProfileDiscussion=Extract<Awaited<ReturnType<typeof profileDiscussion>>,{status:200}>;
