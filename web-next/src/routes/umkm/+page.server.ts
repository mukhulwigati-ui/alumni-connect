import {error,fail,redirect} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {school,validCursor} from '#lib/server/feed.ts';
import {approvedAccess} from '#lib/server/members.ts';
import {canWrite,createTextPost,uuid,validOperation} from '#lib/server/write.ts';
import {photoFromForm,checkPhotoQuota,uploadDiscussionPhoto} from '#lib/server/discussion-photo.ts';
import {categories,statuses,promotionPrefix,parsePromotion,promotionDraft,formatPromotion} from '#lib/promotion.ts';
const hash=async(body:string)=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(body))),b=>b.toString(16).padStart(2,'0')).join('');
export const load:PageServerLoad=async({locals,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
 const access=await approvedAccess(db,user);if(access.status!==200)error(access.status===403?403:503,'UMKM khusus anggota terverifikasi.');
 const category=url.searchParams.get('category')||'',before=url.searchParams.get('before'),key=url.searchParams.get('key'),mine=url.searchParams.get('mine')==='yes';
 if(category&&!categories.some(c=>c===category)||Boolean(before)!==Boolean(key)||before&&!validCursor(before)||key&&!uuid.test(key))error(400,'Filter UMKM tidak valid.');
 let q=db.from('posts').select('id,body,author_id,created_at,photo_attached,is_public,is_repost').eq('school_id',school).eq('is_repost',false).like('body',category?promotionPrefix+'%\nKategori: '+category+'\nStatus: %':promotionPrefix+'%');
 if(mine)q=q.eq('author_id',user.id);
 if(before&&key)q=q.lte('created_at',before).or('created_at.lt.'+before+',and(created_at.eq.'+before+',id.lt.'+key+')');
 const [r,media]=await Promise.all([q.order('created_at',{ascending:false}).order('id',{ascending:false}).limit(20),db.rpc('fam_media_quota_mode',{writing:false})]);
 if(r.error||!Array.isArray(r.data)||r.data.length>20)error(503,'Daftar usaha belum dapat dimuat.');
 const ids=[...new Set(r.data.map(x=>x.author_id))],names=ids.length?await db.from('memberships').select('user_id,display_name').eq('school_id',school).eq('status','approved').in('user_id',ids):{data:[],error:null};
 if(names.error)error(503,'Nama penjual belum dapat dimuat.');
 const labels=new Map(names.data?.map(x=>[x.user_id,x.display_name])),last=r.data.at(-1);
 const rows=await Promise.all(r.data.map(async x=>({id:String(x.id),body:String(x.body),info:parsePromotion(String(x.body)),authorId:String(x.author_id),author:String(labels.get(x.author_id)||'Alumni'),created_at:String(x.created_at),photo:x.photo_attached===true,own:x.author_id===user.id,version:x.author_id===user.id?await hash(String(x.body)):null})));
 const next=r.data.length===20&&last&&validCursor(String(last.created_at))?'?'+new URLSearchParams({category,...(mine?{mine:'yes'}:{}),before:String(last.created_at),key:String(last.id)}):null;
 return {rows,category,mine,next,operation:crypto.randomUUID(),viewer:user.id,quota:access.quota,mediaMode:media.error||typeof media.data!=='number'?4:media.data};
};
export const actions:Actions={
 create:async({locals,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),draft=promotionDraft(f),operation=String(f.get('operation')||''),body=formatPromotion(draft),photo=photoFromForm(f);
  const reject=(status:number,message:string,needsTerms=false,existingId?:string)=>fail(status,{message,needsTerms,draft,operation,existingId});
  if(!validOperation(operation)||!body||photo===false||f.get('contactConsent')!=='yes'||f.get('audience')==='public')return reject(400,'Periksa nama, harga, kategori, status, nomor dan izin publikasi kontak kepada anggota FAM.');
  const access=await canWrite(db,user,f.get('terms')==='yes');if(access.status!==200)return reject(access.status,access.error||'Akses ditolak.',access.needsTerms||false);
  if(photo&&!await checkPhotoQuota(db))return reject(429,'Unggah foto dibatasi sementara.');
  // Current native DB constraint disallows public UMKM posts. Preserve it.
  const r=await createTextPost(db,user,{operation,body,isPublic:false});
  if(!r.id)return reject(r.status||503,r.error||'Promosi belum terkonfirmasi.');
  if(photo){const status=await uploadDiscussionPhoto(db,'post',r.id,photo);if(status!==200&&status!==201)return reject(status===409?409:503,'Promosi tersimpan. Periksa foto atau unggah lagi ke postingan yang sama.',false,r.id);}
  redirect(303,'/umkm?mine=yes');
 },
 update:async({locals,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),id=String(f.get('id')||''),version=String(f.get('version')||''),kind=String(f.get('kind')||'');
  const reject=(status:number,message:string,needsTerms=false)=>fail(status,{message,updateId:id,needsTerms});
  if(!uuid.test(id)||!/^([0-9a-f]{64})$/.test(version)||!['edit','status'].includes(kind))return reject(400,'Perubahan tidak valid.');
  const found=await db.from('posts').select('id,body,author_id,is_public,is_repost').eq('school_id',school).eq('id',id).maybeSingle();
  if(found.error||!found.data)return reject(404,'Promosi tidak tersedia.');
  if(found.data.author_id!==user.id||found.data.is_public||found.data.is_repost)return reject(403,'Hanya pemilik dapat mengubah promosi ini.');
  const current=String(found.data.body),info=parsePromotion(current);
  if(!info||!info.category||!info.status||!info.number||await hash(current)!==version)return reject(409,'Promosi telah berubah atau menggunakan format lama. Muat ulang.');
  let next:string|null;
  if(kind==='status'){
   const status=String(f.get('status')||'');
   if(!statuses.some(s=>s===status)||f.get('confirm')!=='yes')return reject(400,'Konfirmasi perubahan ketersediaan terlebih dahulu.');
   const lines=current.replace(/\r\n/g,'\n').split('\n');lines[4]='Status: '+status;next=lines.join('\n');
  }else{
   if(f.get('contactConsent')!=='yes')return reject(400,'Konfirmasi izin penggunaan kontak usaha.');
   next=formatPromotion(promotionDraft(f));
  }
  if(!next)return reject(400,'Isi promosi tidak valid.');
  const access=await canWrite(db,user,f.get('terms')==='yes');if(access.status!==200)return reject(access.status,access.error||'Akses ditolak.',access.needsTerms||false);
  const r=await db.rpc('fam_web_update_promotion',{sid:school,pid:id,expected_hash:version,new_body:next});
  if(r.error||r.data!==true)return reject(409,'Promosi belum berubah. Muat ulang dan coba lagi.');
  redirect(303,'/umkm?mine=yes#product-'+id);
 }
};
