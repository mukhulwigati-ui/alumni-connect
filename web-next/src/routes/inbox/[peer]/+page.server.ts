import {error,redirect,fail} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {school} from '#lib/server/feed.ts';
import {approvedAccess,availableProfileMedia} from '#lib/server/members.ts';
import {canWrite,uuid,validOperation} from '#lib/server/write.ts';
import {messageId,messageBody,readThread} from '#lib/server/inbox.ts';

export const load:PageServerLoad=async({locals,params,url})=>{
 const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
 if(!uuid.test(params.peer)||params.peer===viewer.id)error(404,'Obrolan tidak tersedia');
 const access=await approvedAccess(db,viewer);if(access.status!==200)error(access.status===403?404:503,'Obrolan tidak tersedia');
 const raw=url.searchParams.get('before'),before=raw===null?null:messageId(raw);if(raw!==null&&before===null)error(400,'Halaman tidak valid');
 const [peer,thread]=await Promise.all([db.from('memberships').select('display_name,status').eq('school_id',school).eq('user_id',params.peer).eq('status','approved').maybeSingle(),readThread(db,params.peer,before)]);
 if(peer.error||thread.status===503)error(503,'Obrolan belum dapat dimuat');
 if(!peer.data||!thread.rows)error(404,'Obrolan tidak tersedia');
 const rows=thread.rows;
 const media=await availableProfileMedia(db,[params.peer+'/avatar']);
 const readThrough=before===null?(rows.find(r=>r.sender_id===params.peer&&!r.deleted_for_all)?.id??null):null;
 return {peer:params.peer,name:peer.data.display_name,hasAvatar:media?media.has(params.peer+'/avatar'):undefined,quota:access.quota,readThrough,before,
  messages:[...rows].reverse().map(({sender_id,...r})=>({...r,own:sender_id===viewer.id})),
  more:rows.length===50?rows.at(-1)!.id:null,operation:crypto.randomUUID()};
};

export const actions:Actions={
 send:async({locals,params,request})=>{
  const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
  if(!uuid.test(params.peer)||params.peer===viewer.id)error(404,'Obrolan tidak tersedia');
  let f:FormData;try{f=await request.formData();}catch{return fail(400,{message:'Formulir tidak valid.'});}
  const body=messageBody(f.get('body')),operation=String(f.get('operation')||'');
  const draft={body:typeof f.get('body')==='string'?String(f.get('body')).slice(0,2000):'',operation};
  if(!body||!validOperation(operation))return fail(400,{message:'Pesan hanya teks/emoji maksimal 2.000 karakter.',draft});
  try{
   const access=await canWrite(db,viewer,f.get('terms')==='yes');
   if(access.status!==200)return fail(access.status,{message:access.error,draft,needsTerms:access.needsTerms||false});
   const result=await db.rpc('fam_dm_send_web',{sid:school,peer:params.peer,message_text:body,submission_id:operation});
   if(result.error){
    const status=result.error.code==='42501'?404:result.error.code==='23505'?409:result.error.code==='22023'||result.error.code==='P0001'?429:503;
    return fail(status,{message:status===409?'Pengiriman ini sudah dipakai. Muat ulang untuk pesan baru.':status===429?'Pengiriman dibatasi sementara.':status===404?'Obrolan tidak tersedia.':'Belum dapat memastikan pesan terkirim. Coba lagi dengan draf sama.',draft});
   }
   if(!messageId(result.data))return fail(503,{message:'Belum dapat memastikan pesan terkirim. Coba lagi dengan draf sama.',draft});
  }catch{return fail(503,{message:'Belum dapat memastikan pesan terkirim. Coba lagi dengan draf sama.',draft});}
  redirect(303,'/inbox/'+params.peer);
 },
 remove:async({locals,params,request})=>{
  const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
  if(!uuid.test(params.peer)||params.peer===viewer.id)error(404,'Obrolan tidak tersedia');
  const access=await approvedAccess(db,viewer);if(access.status!==200)return fail(access.status,{message:'Obrolan tidak tersedia.'});
  const f=await request.formData(),mid=messageId(f.get('mid')),scope=f.get('scope');
  if(!mid||!['self','all'].includes(String(scope))||f.get('confirm')!=='yes')return fail(400,{message:'Konfirmasi penghapusan pesan.'});
  const r=await db.rpc('fam_dm_delete',{sid:school,peer:params.peer,mid,for_all:scope==='all'});
  if(r.error)return fail(r.error.code==='42501'?403:503,{message:'Pesan tidak dapat dihapus.'});
  redirect(303,'/inbox/'+params.peer);
 },
 report:async({locals,params,request})=>{
  const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
  if(!uuid.test(params.peer)||params.peer===viewer.id)error(404,'Obrolan tidak tersedia');
  const access=await approvedAccess(db,viewer);if(access.status!==200)return fail(access.status,{message:'Obrolan tidak tersedia.'});
  const f=await request.formData(),mid=messageId(f.get('mid')),reason=String(f.get('reason')||'').trim();
  if(!mid||mid===Number.MAX_SAFE_INTEGER||reason.length<8||reason.length>500)return fail(400,{message:'Alasan laporan 8–500 karakter.'});
  // Match the message in this specific actual thread, not a forged peer/id.
  const selected=await readThread(db,params.peer,mid+1);
  if(!selected.rows?.some(r=>r.id===mid&&r.sender_id===params.peer&&!r.deleted_for_all))return fail(403,{message:'Pesan tidak dapat dilaporkan.'});
  const r=await db.rpc('fam_dm_report',{sid:school,mid,why:reason});
  if(r.error)return fail(r.error.code==='42501'?403:503,{message:'Laporan belum dapat dikirim.'});
  return {message:'Laporan pesan terkirim ke moderasi.',success:true};
 },
 block:async({locals,params,request})=>{
  const viewer=await locals.verifiedUser(),db=locals.supabase;if(!viewer||!db)redirect(303,'/');
  if(!uuid.test(params.peer)||params.peer===viewer.id)error(404,'Obrolan tidak tersedia');
  const access=await approvedAccess(db,viewer);if(access.status!==200)return fail(access.status,{message:'Obrolan tidak tersedia.'});
  const f=await request.formData();if(f.get('confirm')!=='yes')return fail(400,{message:'Konfirmasi blokir terlebih dahulu.'});
  const r=await db.from('member_preferences').insert({school_id:school,target_id:params.peer,kind:'block'});
  if(r.error&&r.error.code!=='23505')return fail(403,{message:'Blokir tidak dapat disimpan.'});
  redirect(303,'/inbox/preferences');
 }
};
