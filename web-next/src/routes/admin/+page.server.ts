import {error,fail,redirect} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {adminAccess,canAdmin,queues,isQueue,numberCount,roleTitle} from '#lib/server/management.ts';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
import {messageId} from '#lib/server/inbox.ts';

const managedViews=['pending','approved','recent','roles','alerts'];
export const load:PageServerLoad=async({locals,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
 const gate=await adminAccess(db,user);
 if(!gate.role)error(gate.status===403?403:503,'Akses pengelolaan tidak tersedia.');
 const role=gate.role,view=url.searchParams.get('view')||'summary',raw=url.searchParams.get('page')||'0';
 const page=/^\d{1,4}$/.test(raw)?Number(raw):-1;
 if(page<0||page>2000)error(400,'Halaman tidak valid.');
 if(!['summary','resolved','audit',...managedViews,...Object.keys(queues)].includes(view))error(404,'Menu tidak tersedia.');
 if((managedViews.includes(view)&&!canAdmin(role))||(view==='audit'&&role!=='super_admin'))error(403,'Akses pengelolaan tidak tersedia.');
 const sid=school,offset=page*30;
 let rows:Record<string,unknown>[]=[],stats:Record<string,number|null>={},more=false,hasUnreadRegistration=false;
 const result=await (async()=>{
  if(view==='summary')return db.rpc('fam_management_summary',{sid});
  if(isQueue(view))return db.rpc(queues[view],{sid});
  if(view==='pending')return db.rpc('fam_pending',{sid,page_offset:offset});
  if(view==='roles')return db.rpc('fam_management_members',{sid,page_offset:offset});
  if(view==='resolved')return db.rpc('fam_my_resolved_reports',{sid,page_offset:offset});
  if(view==='audit'){
   const before=url.searchParams.get('before');
   if(before&&!messageId(before))error(400,'Halaman tidak valid.');
   return db.rpc('fam_management_audit',{sid,before_id:before?messageId(before):null});
  }
  if(view==='alerts')return db.from('fam_registration_notifications').select('id,registration_status,created_at,read_at').eq('school_id',sid).order('created_at',{ascending:false}).order('id',{ascending:false}).range(offset,offset+29);
  if(view==='approved')return db.from('memberships').select('user_id,display_name,city,profession,graduation_year').eq('school_id',sid).eq('status','approved').order('display_name').order('user_id').range(page*20,page*20+19);
  const end=new Date(),start=new Date(end.getTime()-7*86400000);
  return db.from('posts').select('id,body,created_at').eq('school_id',sid).gte('created_at',start.toISOString()).lte('created_at',end.toISOString()).order('created_at',{ascending:false}).order('id',{ascending:false}).range(page*20,page*20+19);
 })();
 if(result.error)error(503,'Data pengelolaan belum dapat dimuat.');
 if(view==='summary'){
  if(!result.data||typeof result.data!=='object'||Array.isArray(result.data))error(503,'Statistik tidak tersedia.');
  const keys=['open_reports','open_profile_reports','open_message_reports','my_resolved_7d',...(canAdmin(role)?['approved','pending','posts_7d']:[])];
  stats=Object.fromEntries(keys.map(k=>[k,numberCount(result.data[k])]));
  if(canAdmin(role)){
   const n=await db.from('fam_registration_notifications').select('id').eq('school_id',sid).is('read_at',null).limit(1);
   if(n.error)error(503,'Notifikasi belum dapat dimuat.');
   hasUnreadRegistration=Boolean(n.data?.length);
  }
 }else{
  if(!Array.isArray(result.data)||result.data.length>30)error(503,'Daftar tidak tersedia.');
  // Explicit projection prevents unexpected fields or secrets reaching HTML.
  const fields=view==='alerts'?['id','registration_status','created_at','read_at']:view==='pending'||view==='approved'?['user_id','display_name','graduation_year','city','profession']:view==='roles'?['user_id','display_name','management_role']:view==='audit'?['id','actor_id','target_id','previous_role','new_role','reason','changed_at']:view==='recent'?['id','body','created_at']:view==='resolved'?['id','post_id','reason','resolved_at']:['id','post_id','comment_id','target_id','reason','body'];
  rows=result.data.map((r:Record<string,unknown>)=>Object.fromEntries(fields.map(k=>[k,r[k]??null])));
  more=!isQueue(view)&&rows.length===(['approved','recent'].includes(view)?20:30);
 }
 return {role,title:roleTitle(role),view,stats,rows,page,more,hasUnreadRegistration,quota:gate.quota??4};
};
export const actions:Actions={
 act:async({locals,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const gate=await adminAccess(db,user);if(!gate.role)return fail(gate.status,{message:'Akses pengelolaan tidak tersedia.'});
  if((gate.quota??4)>=3)return fail(429,{message:'Perubahan dibatasi sementara demi kuota.'});
  const f=await request.formData(),kind=String(f.get('kind')||''),id=String(f.get('id')||''),decision=String(f.get('decision')||'');
  if(f.get('confirm')!=='yes')return fail(400,{message:'Konfirmasi tindakan terlebih dahulu.'});
  const sid=school;let result;
  if(kind==='pending'){
   if(!canAdmin(gate.role))return fail(403,{message:'Akses ditolak.'});
   if(!uuid.test(id)||!['approved','rejected'].includes(decision))return fail(400,{message:'Tindakan tidak valid.'});
   result=await db.rpc('fam_decide',{sid,target:id,decision});
  }else if(kind==='roles'){
   if(!canAdmin(gate.role))return fail(403,{message:'Akses ditolak.'});
   const reason=String(f.get('reason')||'').trim();
   if(!uuid.test(id)||reason.length<8||reason.length>240||!['super_admin','admin','moderator','member'].includes(decision))return fail(400,{message:'Tindakan tidak valid.'});
   if(gate.role==='admin'&&!['moderator','member'].includes(decision))return fail(403,{message:'Akses ditolak.'});
   result=await db.rpc('fam_change_management_role',{sid,target_id:id,requested_role:decision,reason});
  }else if(kind==='alerts'){
   if(!canAdmin(gate.role))return fail(403,{message:'Akses ditolak.'});
   if(!uuid.test(id)||decision!=='read')return fail(400,{message:'Tindakan tidak valid.'});
   result=await db.from('fam_registration_notifications').update({read_at:new Date().toISOString()}).eq('school_id',sid).eq('id',id).is('read_at',null);
  }else if(isQueue(kind)){
   const rid=messageId(id);
   if(!rid||!['resolve','remove'].includes(decision)||decision==='remove'&&!['posts','comments'].includes(kind))return fail(400,{message:'Tindakan tidak valid.'});
   const name=kind==='comments'?'fam_act_comment_report':kind==='profiles'?'fam_resolve_profile_report':kind==='messages'?'fam_dm_resolve_report':decision==='remove'?'fam_remove_reported_post':'fam_resolve_report';
   result=await db.rpc(name,kind==='comments'?{sid,rid,decision}:{sid,rid});
  }else return fail(400,{message:'Tindakan tidak valid.'});
  if(result.error)return fail(result.error.code==='42501'?403:409,{message:'Tindakan ditolak atau data sudah berubah. Muat ulang.'});
  redirect(303,'/admin?view='+kind);
 }
};
