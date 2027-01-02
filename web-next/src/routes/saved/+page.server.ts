import {error,redirect,fail} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {school} from '#lib/server/feed.ts';
import {count,loadExtras,setReaction,votePoll} from '#lib/server/interactions.ts';
import {approvedAccess,safeRole} from '#lib/server/members.ts';
const pageSize=20;
export const load:PageServerLoad=async({locals,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;
 if(!user||!db)redirect(303,'/');
 const access=await approvedAccess(db,user);if(access.status!==200)error(access.status===403?403:503,'Postingan tersimpan belum dapat diakses');
 const raw=url.searchParams.get('page')||'0',page=/^\d{1,3}$/.test(raw)?Number(raw):-1;
 if(page<0||page>500)error(400,'Halaman tidak valid');
 const [bookmarks,media]=await Promise.all([
  db.from('post_bookmarks').select('post_id,created_at,posts!inner(id,author_id,body,created_at,photo_attached,is_public,school_id,is_repost,original_post_id,poll_options,poll_closes_at,view_count)').eq('user_id',user.id).eq('posts.school_id',school).order('created_at',{ascending:false}).order('post_id').range(page*pageSize,page*pageSize+pageSize),
  db.rpc('fam_media_quota_mode',{writing:false})
 ]);
 if(bookmarks.error)error(503,'Postingan tersimpan belum dapat dimuat');
 type Post={id:string;author_id:string;body:string;created_at:string;photo_attached:boolean;view_count:unknown;is_public:boolean;is_repost:boolean;original_post_id:string|null;poll_options:string[]|null;poll_closes_at:string|null};
 const posts=(bookmarks.data||[]).slice(0,pageSize).map(row=>row.posts as unknown as Post);
 const ids=[...new Set(posts.map(row=>row.author_id))];
 const [names,metrics,extras]=await Promise.all([ids.length?db.rpc('fam_web_feed_authors',{sid:school,target_ids:ids}):{data:[],error:null},posts.length?db.rpc('fam_post_metrics',{ids:posts.map(p=>p.id)}):{data:[],error:null},loadExtras(db,posts)]);
 if(names.error)error(503,'Nama alumni belum dapat dimuat');
 const labels=new Map<string,{display_name:string;management_role:unknown}>((names.data||[]).map((row:{user_id:string;display_name:string;management_role:unknown})=>[row.user_id,row]));
 const metric=new Map<string,{liked:boolean;likes:number;comments:number}>(metrics.error?[]:(metrics.data||[]).map((r:any)=>[r.post_id,{liked:r.liked===true,likes:count(r.likes),comments:count(r.comments)}]));
 return {posts:posts.map(row=>({id:row.id,author_id:row.author_id,body:row.body,created_at:row.created_at,photo_attached:row.photo_attached,is_public:row.is_public,is_repost:row.is_repost,author:labels.get(row.author_id)?.display_name||'Alumni',role:safeRole(labels.get(row.author_id)?.management_role),views:count(row.view_count),own:row.author_id===user.id,metric:metric.get(row.id)||null,...extras[row.id]})),quota:access.quota,page,more:(bookmarks.data||[]).length>pageSize,mediaMode:media.error||typeof media.data!=='number'?4:media.data};
};

export const actions:Actions={
 react:async({locals,request,url})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),kind=String(f.get('kind')||''),desired=String(f.get('desired')||'');
  if(kind==='bookmark'&&desired!=='no')return fail(400,{message:'Gunakan beranda untuk menyimpan postingan.'});
  const r=await setReaction(db,user,String(f.get('postId')||''),kind,desired);
  if(r.status!==200)return fail(r.status,{message:r.message});
  const page=url.searchParams.get('page')||'0';redirect(303,'/saved?page='+(/^\d{1,3}$/.test(page)&&+page<=500?page:'0'));
 },
 vote:async({locals,request,url})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),r=await votePoll(db,user,String(f.get('postId')||''),Number(f.get('choice')));
  if(r.status!==200)return fail(r.status,{message:r.message});
  const page=url.searchParams.get('page')||'0';redirect(303,'/saved?page='+(/^\d{1,3}$/.test(page)&&+page<=500?page:'0'));
 }
};
