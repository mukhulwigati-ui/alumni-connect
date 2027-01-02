import type { SupabaseClient, User } from '@supabase/supabase-js';
import {safeNotificationCount} from '#lib/notifications.ts';
import {safeRole} from '#lib/server/members.ts';
import {count,loadExtras} from '#lib/server/interactions.ts';
export const school = '7612b62c-9db4-46a8-8fb2-77be080e25d1';
export const pageSize = 20;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
// Keep PostgREST's exact fractional seconds, including microseconds. JS Date
// round-tripping a cursor could skip posts created in the same millisecond.
export const validCursor=(v:string)=>/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$/.test(v)&&Number.isFinite(Date.parse(v));
export type FeedParams={term:string;tag:string|null;mode:'latest'|'ranked';before:string|null;key:string|null};
export function feedParams(url:URL):FeedParams|null{
 const raw=url.searchParams.get('q')?.trim()||'',mode=url.searchParams.get('mode')||'latest',before=url.searchParams.get('before'),key=url.searchParams.get('key');
 if(raw.length>100||/\p{Cc}/u.test(raw)||!['latest','ranked'].includes(mode)||Boolean(before)!==Boolean(key)||before&&!validCursor(before)||key&&!uuid.test(key))return null;
 const tag=/^#([\p{L}\p{N}_]{1,64})$/u.exec(raw)?.[1]?.toLowerCase()||null;
 const term=tag?raw:raw.replace(/[%_\\]/g,' ').trim();
 if(raw&&!term)return null;
 return {term,tag,mode:mode as FeedParams['mode'],before,key};
}
type Row={id:string;author_id:string;body:string;created_at:string;photo_attached:boolean;view_count?:unknown;is_public:boolean;is_repost:boolean;original_post_id:string|null;poll_options?:string[]|null;poll_closes_at?:string|null};
type Metric={likes?:unknown;comments?:unknown;reposts?:unknown;id?:unknown;post_id?:unknown};
function score(post:Row,metric:Metric|undefined,now:number){
 const count=(v:unknown)=>{const n=typeof v==='number'?v:typeof v==='string'&&/^\d{1,15}$/.test(v)?Number(v):0;return Number.isFinite(n)&&n>0?n:0;};
 const time=Date.parse(post.created_at),hours=Number.isFinite(time)?Math.max(0,Math.floor((now-time)/60000)/60):720;
 const likes=Math.min(1,Math.log1p(count(metric?.likes))/Math.log(51)),comments=Math.min(1,Math.log1p(count(metric?.comments))/Math.log(21)),reposts=Math.min(1,Math.log1p(count(metric?.reposts))/Math.log(21));
 return .55/(1+hours/24)+.15*likes+.20*comments+.10*reposts;
}
// Same native weights and diversity rule, scoped to the already fetched page.
// Ranking is optional; both modes reuse the same bounded interaction batch.
export function rankRows(rows:Row[],metrics:Metric[],now=Date.now()){
 const by=new Map(metrics.map(m=>[String(m.post_id??m.id),m]));
 const sorted=rows.map((r,i)=>({r,i,s:score(r,by.get(r.id),now)})).sort((a,b)=>b.s-a.s||a.i-b.i);
 const authors=new Set<string>(),contents=new Set<string>(),first:Row[]=[],deferred:Row[]=[];
 for(const {r} of sorted){
  const body=r.body.toLowerCase().trim().replace(/\s+/g,' '),content=r.is_repost&&r.original_post_id?'repost:'+r.original_post_id:body.length>=24?'body:'+body:null;
  if(authors.has(r.author_id)||content&&contents.has(content))deferred.push(r);
  else{first.push(r);authors.add(r.author_id);if(content)contents.add(content);}
 }
 return [...first,...deferred];
}
export async function loadFeed(db:SupabaseClient,user:User,params:FeedParams) {
 const [quota,initialMembership] = await Promise.all([db.rpc('fam_quota_mode'),db.from('memberships').select('display_name,status').eq('user_id',user.id).eq('school_id',school).maybeSingle()]);
 if(quota.error||typeof quota.data!=='number'||!Number.isInteger(quota.data)||quota.data<0||quota.data>4)return {state:'unavailable' as const};
 if(quota.data>=4)return {state:'maintenance' as const};
 let membership=initialMembership;
 if(membership.error)return {state:'unavailable' as const};
 if(!membership.data){
  // Exactly the existing verified-email claim: no client identity or role arguments.
  const claim=await db.rpc('fam_claim_imported_alumni');
  if(claim.error)return {state:'unavailable' as const};
  if(claim.data===true){
   membership=await db.from('memberships').select('display_name,status').eq('user_id',user.id).eq('school_id',school).maybeSingle();
   if(membership.error)return {state:'unavailable' as const};
  }
  if(!membership.data)return {state:'pending' as const,canApply:true};
 }
 if(membership.data?.status!=='approved')return {state:'pending' as const};
 let q=db.from('posts').select('id,author_id,body,created_at,photo_attached,is_public,is_repost,original_post_id,poll_options,poll_closes_at,view_count').eq('school_id',school);
 if(params.tag)q=q.contains('hashtags',[params.tag]);else if(params.term)q=q.ilike('body','%'+params.term+'%');
 if(params.before&&params.key)q=q.lte('created_at',params.before).or('created_at.lt.'+params.before+',and(created_at.eq.'+params.before+',id.lt.'+params.key+')');
 const [mediaQuota,posts,notices]=await Promise.all([db.rpc('fam_media_quota_mode',{writing:false}),q.order('created_at',{ascending:false}).order('id',{ascending:false}).limit(pageSize),!params.before&&!params.term?db.rpc('fam_web_notifications',{sid:school,page_offset:0,badge_only:true}):{error:null,data:null}]);
 if(posts.error||!Array.isArray(posts.data)||posts.data.length>pageSize)return {state:'unavailable' as const};
 const rows=posts.data as Row[],ids=[...new Set([user.id,...rows.map(r=>r.author_id)])],last=rows.at(-1);
 const [authors,metrics,extras]=await Promise.all([ids.length?db.rpc('fam_web_feed_authors',{sid:school,target_ids:ids}):{data:[],error:null},rows.length?db.rpc('fam_post_metrics',{ids:rows.map(r=>r.id)}):{data:null,error:null},loadExtras(db,rows)]);
 if(authors.error)return {state:'unavailable' as const};
 const names=new Map<string,{display_name:string;management_role:unknown}>((authors.data||[]).map((a:{user_id:string;display_name:string;management_role:unknown})=>[a.user_id,a]));
 const mediaMode=!mediaQuota.error&&typeof mediaQuota.data==='number'&&Number.isInteger(mediaQuota.data)&&mediaQuota.data>=0&&mediaQuota.data<=4?mediaQuota.data:4;
 const individual=new Map(!metrics.error&&Array.isArray(metrics.data)?metrics.data.map(r=>[r.post_id,{likes:count(r.likes),comments:count(r.comments),liked:r.liked===true,bookmarked:r.bookmarked===true}]):[]);
 const ranked=params.mode==='ranked'&&!params.term&&!metrics.error&&Array.isArray(metrics.data);
 const ordered=ranked?rankRows(rows,metrics.data):rows;
 const more=rows.length===pageSize&&last&&validCursor(last.created_at)?'/feed?'+new URLSearchParams({mode:params.mode,...(params.term?{q:params.term}:{}),before:last.created_at,key:last.id}):null;
 return {state:'approved' as const,notificationCount:notices.error||!notices.data?null:safeNotificationCount(notices.data.unread)+safeNotificationCount(notices.data.inbox),mediaMode,quotaMode:quota.data,viewerId:user.id,viewerRole:safeRole(names.get(user.id)?.management_role),name:membership.data.display_name,mode:params.mode,term:params.term,more,ranked,rankingFailed:params.mode==='ranked'&&!params.term&&Boolean(metrics.error),posts:ordered.map(r=>({id:r.id,body:r.body,created_at:r.created_at,photo_attached:r.photo_attached,is_public:r.is_public,is_repost:r.is_repost,authorId:r.author_id,author:names.get(r.author_id)?.display_name||'Alumni',authorRole:safeRole(names.get(r.author_id)?.management_role),views:count(r.view_count),...extras[r.id],metric:individual.get(r.id)||null}))};
}
