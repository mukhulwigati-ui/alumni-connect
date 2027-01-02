import {error,fail,redirect} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {approvedAccess} from '#lib/server/members.ts';
import {school} from '#lib/server/feed.ts';
import {validKind,entryTable,entryTitle,entryFields} from '#lib/bulletin.ts';
import {adminAccess,canAdmin} from '#lib/server/management.ts';
import {canWrite,uuid} from '#lib/server/write.ts';
const offsetDate=(v:string)=>{
 if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(v))return null;
 const iso=v+':00+07:00',d=new Date(iso);
 return Number.isFinite(d.getTime())&&new Date(d.getTime()+7*3600000).toISOString().slice(0,16)===v?d.toISOString():null;
};
export const load:PageServerLoad=async({locals,params,url})=>{
 if(!validKind(params.kind))error(404,'Halaman tidak tersedia.');
 const kind=params.kind,user=await locals.verifiedUser(),db=locals.supabase;
 if(!user||!db)redirect(303,'/');
 const access=await approvedAccess(db,user);if(access.status!==200)error(access.status===403?403:503,'Akses tidak tersedia.');
 const page=Number(url.searchParams.get('page')||0);if(!Number.isInteger(page)||page<0||page>1000)error(400,'Halaman tidak valid.');
 const past=kind==='agenda'&&url.searchParams.get('past')==='yes',at=new Date().toISOString(),field=kind==='agenda'?'starts_at':'created_at',asc=kind==='agenda'&&!past;
 let q=db.from(entryTable(kind)).select(entryFields(kind)).eq('school_id',school);
 if(kind==='agenda')q=q.or(past?'ends_at.lt.'+at+',and(ends_at.is.null,starts_at.lt.'+at+')':'ends_at.gte.'+at+',and(ends_at.is.null,starts_at.gte.'+at+')');
 const [result,role,media]=await Promise.all([q.order(field,{ascending:asc}).order('id',{ascending:asc}).range(page*20,page*20+19),db.rpc('fam_management_role',{sid:school}),db.rpc('fam_media_quota_mode',{writing:false})]);
 if(result.error||!Array.isArray(result.data)||result.data.length>20)error(503,'Daftar belum dapat dimuat.');
 const rows=result.data as unknown as {id:string;title:string;body:string;created_at:string;photo_key:string|null;location?:string;starts_at?:string;ends_at?:string|null}[];
 const manual=Boolean(media.error)||typeof media.data!=='number'||media.data<0||media.data>=4;
 return {kind,title:entryTitle(kind),rows,page,past,more:rows.length===20,admin:!role.error&&(role.data==='admin'||role.data==='super_admin'),quota:access.quota,manual};
};
export const actions:Actions={
 save:async({locals,params,request})=>{
  if(!validKind(params.kind))return fail(404,{message:'Halaman tidak tersedia.'});
  const kind=params.kind,user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const gate=await adminAccess(db,user);if(!gate.role||!canAdmin(gate.role))return fail(403,{message:'Hanya admin yang boleh mengubah pengumuman dan agenda.'});
  const f=await request.formData(),id=String(f.get('id')||''),title=String(f.get('title')||'').trim(),body=String(f.get('body')||'').trim(),operation=String(f.get('operation')||'');
  const draft={id,title,body,operation,location:String(f.get('location')||'').trim(),starts_at:String(f.get('starts_at')||''),ends_at:String(f.get('ends_at')||'')};
  if(id&&!uuid.test(id)||!title||title.length>160||!body||body.length>5000)return fail(400,{message:'Judul atau isi tidak valid.',draft});
  const row:Record<string,unknown>={title,body};
  if(kind==='agenda'){
   const starts=offsetDate(draft.starts_at),ends=draft.ends_at?offsetDate(draft.ends_at):null;
   if(!draft.location||draft.location.length>200||!starts||draft.ends_at&&!ends||ends&&ends<=starts)return fail(400,{message:'Periksa lokasi dan waktu acara (WIB).',draft});
   Object.assign(row,{location:draft.location,starts_at:starts,ends_at:ends});
  }
  const access=await canWrite(db,user,f.get('terms')==='yes');if(access.status!==200)return fail(access.status,{message:access.error,draft,needsTerms:access.needsTerms||false});
  // Existing schema does not provide a client nonce. Never auto-retry insertion:
  // if response is uncertain, check the list before manually creating another.
  const result=id?await db.from(entryTable(kind)).update(row).eq('school_id',school).eq('id',id).select('id').single():await db.from(entryTable(kind)).insert({school_id:school,...row}).select('id').single();
  if(result.error||!result.data?.id)return fail(409,{message:'Penyimpanan belum terkonfirmasi. Periksa daftar sebelum mencoba lagi.',draft});
  redirect(303,'/bulletin/'+kind+(kind==='agenda'&&String(row.ends_at||row.starts_at)<new Date().toISOString()?'?past=yes':''));
 },
 remove:async({locals,params,request})=>{
  if(!validKind(params.kind))return fail(404,{message:'Halaman tidak tersedia.'});
  const kind=params.kind,user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const gate=await adminAccess(db,user);if(!gate.role||!canAdmin(gate.role))return fail(403,{message:'Akses ditolak.'});
  if((gate.quota??4)>=3)return fail(429,{message:'Perubahan dibatasi sementara.'});
  const f=await request.formData(),id=String(f.get('id')||''),key=String(f.get('key')||''),scope=String(f.get('scope')||'');
  if(!uuid.test(id)||f.get('confirm')!=='yes'||!['entry','photo'].includes(scope)||scope==='photo'&&!uuid.test(key))return fail(400,{message:'Konfirmasi tindakan terlebih dahulu.'});
  if(scope==='photo'){
   // Recheck fixed school, then existing compare-and-swap and database admin guard.
   const entry=await db.from(entryTable(kind)).select('id,photo_key').eq('school_id',school).eq('id',id).maybeSingle();
   if(entry.error||entry.data?.photo_key!==key)return fail(409,{message:'Foto sudah berubah. Muat ulang.'});
   const r=await db.rpc('fam_set_bulletin_photo',{kind,target_id:id,new_key:null,previous_key:key,proof:null});
   if(r.error||r.data!==true)return fail(409,{message:'Foto belum dihapus. Muat ulang.'});
  }else{
   const r=await db.from(entryTable(kind)).delete().eq('school_id',school).eq('id',id).select('id').single();
   if(r.error||!r.data)return fail(409,{message:'Entri belum dihapus. Muat ulang.'});
  }
  redirect(303,'/bulletin/'+kind);
 }
};
