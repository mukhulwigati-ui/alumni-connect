import {error,redirect} from '@sveltejs/kit';
import type {PageServerLoad} from './$types';
import {school} from '#lib/server/feed.ts';
import {loadExtras} from '#lib/server/interactions.ts';
import {approvedAccess} from '#lib/server/members.ts';
const pageSize=20;
export const load:PageServerLoad=async({locals,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;
 if(!user||!db)redirect(303,'/');
 const access=await approvedAccess(db,user);if(access.status!==200)error(access.status===403?403:503,'Postingan tersimpan belum dapat diakses');
 const raw=url.searchParams.get('page')||'0',page=/^\d{1,3}$/.test(raw)?Number(raw):-1;
 if(page<0||page>500)error(400,'Halaman tidak valid');
 const [bookmarks,media]=await Promise.all([
  db.from('post_bookmarks').select('post_id,created_at,posts!inner(id,author_id,body,created_at,photo_attached,is_public,school_id,is_repost,original_post_id,poll_options,poll_closes_at)').eq('user_id',user.id).eq('posts.school_id',school).order('created_at',{ascending:false}).order('post_id').range(page*pageSize,page*pageSize+pageSize),
  db.rpc('fam_media_quota_mode',{writing:false})
 ]);
 if(bookmarks.error)error(503,'Postingan tersimpan belum dapat dimuat');
 type Post={id:string;author_id:string;body:string;created_at:string;photo_attached:boolean;is_public:boolean;is_repost:boolean;original_post_id:string|null;poll_options:string[]|null;poll_closes_at:string|null};
 const posts=(bookmarks.data||[]).slice(0,pageSize).map(row=>row.posts as unknown as Post);
 const ids=[...new Set(posts.map(row=>row.author_id))];
 const names=ids.length?await db.from('memberships').select('user_id,display_name').eq('school_id',school).eq('status','approved').in('user_id',ids):{data:[],error:null};
 if(names.error)error(503,'Nama alumni belum dapat dimuat');
 const extras=await loadExtras(db,posts);
 const labels=new Map(names.data?.map(row=>[row.user_id,row.display_name]));
 return {posts:posts.map(row=>({id:row.id,author_id:row.author_id,body:row.body,created_at:row.created_at,photo_attached:row.photo_attached,is_public:row.is_public,is_repost:row.is_repost,author:labels.get(row.author_id)||'Alumni',...extras[row.id]})),page,more:(bookmarks.data||[]).length>pageSize,mediaMode:media.error||typeof media.data!=='number'?4:media.data};
};
