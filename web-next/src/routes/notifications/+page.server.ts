import {error,fail,redirect} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {approvedAccess} from '#lib/server/members.ts';
import {school} from '#lib/server/feed.ts';
import {notificationData} from '#lib/server/notifications.ts';
import {uuid} from '#lib/server/write.ts';
export const load:PageServerLoad=async({locals,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
 const access=await approvedAccess(db,user);if(access.status!==200)error(access.status===403?403:503,'Notifikasi tidak tersedia');
 const raw=url.searchParams.get('page')||'0',page=/^[0-9]$/.test(raw)?Number(raw):-1;
 if(page<0||page>9)error(400,'Halaman tidak valid');
 const r=await db.rpc('fam_web_notifications',{sid:school,page_offset:page*30,badge_only:false});
 const data=r.error?null:notificationData(r.data);
 if(!data)error(503,'Notifikasi belum dapat dimuat');
 return {...data,page,quota:access.quota};
};
export const actions:Actions={open:async({locals,request})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
 const access=await approvedAccess(db,user);if(access.status!==200)return fail(access.status,{message:'Notifikasi tidak tersedia'});
 if(access.quota>=3)return fail(429,{message:'Penandaan sementara dibatasi untuk menjaga kuota.'});
 const f=await request.formData(),kind=String(f.get('kind')||''),id=String(f.get('id')||'');
 if(!['reply','mention','registration'].includes(kind)||!uuid.test(id))return fail(400,{message:'Notifikasi tidak valid'});
 const r=await db.rpc('fam_web_open_notification',{sid:school,notice_kind:kind,notice_id:id});
 if(r.error||!r.data||r.data.kind!==kind)return fail(404,{message:'Notifikasi tidak tersedia'});
 if(kind==='registration')redirect(303,'/admin?view=pending');
 const pid=String(r.data.post_id),cid=r.data.comment_id;
 if(!uuid.test(pid)||cid!=null&&!uuid.test(String(cid)))return fail(404,{message:'Postingan tidak tersedia'});
 redirect(303,'/app/post/'+pid+(cid?'#comment-'+cid:''));
}};
