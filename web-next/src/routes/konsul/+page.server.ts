import {error,redirect} from '@sveltejs/kit';
import type {PageServerLoad} from './$types';
import {approvedAccess,availableProfileMedia} from '#lib/server/members.ts';
import {school,validCursor} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
import {konsulKey,konsulLabel,konsulTabs} from '#lib/konsul.ts';
export const load:PageServerLoad=async({locals,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
 const access=await approvedAccess(db,user);if(access.status!==200)error(access.status===403?403:503,'Konsul khusus anggota terverifikasi.');
 const q=url.searchParams.get('q')?.trim()||'',city=konsulKey(url.searchParams.get('city')),tab=url.searchParams.get('tab')||'members',raw=url.searchParams.get('page')||'0',before=url.searchParams.get('before'),key=url.searchParams.get('key');
 const page=/^\d{1,4}$/.test(raw)?Number(raw):-1;
 if(q.length>80||/\p{Cc}/u.test(q)||city&&(city.length>100||/\p{Cc}/u.test(city))||!Object.hasOwn(konsulTabs,tab)||page<0||page>1000||Boolean(before)!==Boolean(key)||before&&!validCursor(before)||key&&!uuid.test(key))error(400,'Pilihan Konsul tidak valid.');
 if(!city){
  const r=await db.rpc('fam_web_konsul_groups',{sid:school,search_term:q,page_offset:page*20});
  if(r.error||!Array.isArray(r.data)||r.data.length>21)error(503,'Konsul belum dapat dimuat.');
  return {city:null,title:'Konsul',tab,q,page,more:r.data.length===21,groups:r.data.slice(0,20).map(x=>({key:String(x.city_key),label:konsulLabel(String(x.city_key)),total:Number(x.total)||0,own:x.own===true})),members:[],posts:[],next:null,mediaMode:4,viewerId:user.id};
 }
 if(tab==='members'){
  const r=await db.rpc('fam_web_konsul_members',{sid:school,city_key:city,page_offset:page*20});
  if(r.error||!Array.isArray(r.data)||r.data.length>21)error(503,'Anggota Konsul belum dapat dimuat.');
  const visible=r.data.slice(0,20),available=await availableProfileMedia(db,visible.map(x=>String(x.user_id)+'/avatar'));
  return {city,title:konsulLabel(city),tab,q,page,more:r.data.length===21,groups:[],members:visible.map(x=>({avatar:available?available.has(String(x.user_id)+'/avatar'):undefined,id:String(x.user_id),name:String(x.display_name),city:x.city,profession:x.profession,graduation_year:x.graduation_year,cohort_number:x.cohort_number,mention_handle:x.mention_handle})),posts:[],next:null,mediaMode:4,viewerId:user.id};
 }
 const [r,media]=await Promise.all([db.rpc('fam_web_konsul_posts',{sid:school,city_key:city,kind:tab,before_time:before||null,before_id:key||null}),db.rpc('fam_media_quota_mode',{writing:false})]);
 if(r.error||!Array.isArray(r.data)||r.data.length>20)error(503,'Postingan Konsul belum dapat dimuat.');
 const last=r.data.at(-1),next=r.data.length===20&&last&&validCursor(String(last.created_at))?'?'+new URLSearchParams({city,tab,before:String(last.created_at),key:String(last.id)}):null;
 return {city,title:konsulLabel(city),tab,q,page,more:false,groups:[],members:[],posts:r.data.map(x=>({id:String(x.id),body:String(x.body),authorId:String(x.author_id),author:String(x.display_name),created_at:String(x.created_at),photo_attached:x.photo_attached===true,is_repost:x.is_repost===true})),next,mediaMode:media.error||typeof media.data!=='number'?4:media.data,viewerId:user.id};
};
