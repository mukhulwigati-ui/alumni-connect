import {redirect,fail,error} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {school} from '#lib/server/feed.ts';
import {photoFromForm,checkPhotoQuota,uploadDiscussionPhoto} from '#lib/server/discussion-photo.ts';
import {uuid,validOperation,canWrite,createComment} from '#lib/server/write.ts';
const pageSize=30;
const postFields='id,author_id,body,created_at,photo_attached,is_public,is_repost';
export const load:PageServerLoad=async({locals,params,url})=>{
 const user=await locals.verifiedUser();const db=locals.supabase;
 if(!user||!db)redirect(303,'/');
 if(!uuid.test(params.id))error(404,'Postingan tidak tersedia');
 const quota=await db.rpc('fam_quota_mode');
 if(quota.error||typeof quota.data!=='number'||quota.data<0||quota.data>4||!Number.isInteger(quota.data))error(503,'Beranda belum dapat dimuat');
 if(quota.data>=4)error(503,'Komunitas sedang dibatasi');
 const found=await db.from('posts').select(postFields).eq('school_id',school).eq('id',params.id).maybeSingle();
 if(found.error)error(503,'Postingan belum dapat dimuat');
 if(!found.data)error(404,'Postingan tidak tersedia');
 let q=db.from('post_comments').select('id,post_id,parent_id,author_id,body,created_at,photo_attached').eq('post_id',params.id);
 const before=url.searchParams.get('before'),key=url.searchParams.get('key');
 if(before||key){
  // Strict canonical timestamps and UUIDs prevent untrusted PostgREST filters.
  if(!before||!key||!uuid.test(key)||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(before)||!Number.isFinite(Date.parse(before)))error(400,'Halaman tidak valid');
  q=q.lte('created_at',before).or('created_at.lt.'+before+',and(created_at.eq.'+before+',id.lt.'+key+')');
 }
 const [comments,media,metrics]=await Promise.all([q.order('created_at',{ascending:false}).order('id',{ascending:false}).limit(pageSize),db.rpc('fam_media_quota_mode',{writing:false}),db.rpc('fam_post_metrics',{ids:[params.id]})]);
 if(comments.error)error(503,'Komentar belum dapat dimuat');
 const rows=comments.data||[];
 const ids=[...new Set([found.data.author_id,...rows.map(c=>c.author_id)])];
 const names=await db.from('memberships').select('user_id,display_name').eq('school_id',school).eq('status','approved').in('user_id',ids);
 if(names.error)error(503,'Nama alumni belum dapat dimuat');
 const labels=new Map(names.data?.map(n=>[n.user_id,n.display_name]));
 const name=(id:string)=>labels.get(id)||'Alumni';
 const timestamps=(v:string)=>new Date(v).toISOString();
 const last=rows.at(-1);
 const metric=metrics.error?null:metrics.data?.[0];
 const interactions=metric?{liked:metric.liked===true,bookmarked:metric.bookmarked===true,likes:Number(metric.likes)||0,comments:Number(metric.comments)||0}:null;
 return {interactions,post:{id:found.data.id,body:found.data.body,photo_attached:found.data.photo_attached,is_public:found.data.is_public,own:found.data.author_id===user.id,is_repost:found.data.is_repost,author:name(found.data.author_id),created_at:timestamps(found.data.created_at)},
  comments:rows.map(c=>({id:c.id,parent_id:c.parent_id,body:c.body,own:c.author_id===user.id,author:name(c.author_id),created_at:timestamps(c.created_at),photo_attached:c.photo_attached})),
  mediaMode:!media.error&&typeof media.data==='number'?media.data:4,quotaMode:quota.data,
  operation:crypto.randomUUID(),actionUrl:before&&key?'?/comment&'+new URLSearchParams({before,key}):'?/comment',replyOperations:Object.fromEntries(rows.map(c=>[c.id,crypto.randomUUID()])),
  more:rows.length===pageSize&&last?'?'+new URLSearchParams({before:timestamps(last.created_at),key:last.id}):null
 };
};
export const actions:Actions={
 reaction:async({locals,params,request})=>{
  const user=await locals.verifiedUser();const db=locals.supabase;
  if(!user||!db)redirect(303,'/');
  if(!uuid.test(params.id))error(404,'Postingan tidak tersedia');
  let f:FormData;try{f=await request.formData();}catch{return fail(400,{message:'Formulir tidak valid.',reactionError:true});}
  const kind=f.get('kind'),desired=f.get('desired');
  if(!['like','bookmark'].includes(String(kind))||!['yes','no'].includes(String(desired)))return fail(400,{message:'Pilihan tidak valid.',reactionError:true});
  try{
   const post=await db.from('posts').select('id,author_id,photo_attached').eq('school_id',school).eq('id',params.id).maybeSingle();
   if(post.error)return fail(503,{message:'Postingan belum dapat diperiksa.',reactionError:true});
   if(!post.data)return fail(404,{message:'Postingan tidak tersedia.',reactionError:true});
   const table=kind==='like'?'post_likes':'post_bookmarks';
   if(desired==='yes'){
    const quota=await db.rpc('fam_quota_mode');
    if(quota.error||typeof quota.data!=='number'||quota.data<0||quota.data>4||!Number.isInteger(quota.data))return fail(503,{message:'Kuota belum dapat diperiksa.',reactionError:true});
    if(quota.data>=3)return fail(429,{message:'Pengiriman dibatasi sementara untuk menjaga kuota.',reactionError:true});
    const inserted=await db.from(table).insert({post_id:params.id});
    // Unique key is caller+post. Repeated desired=true is a no-op, not a toggle.
    if(inserted.error&&inserted.error.code!=='23505')return fail(503,{message:'Tindakan belum berhasil. Coba lagi.',reactionError:true});
   }else{
    const removed=await db.from(table).delete().eq('user_id',user.id).eq('post_id',params.id);
    if(removed.error)return fail(503,{message:'Tindakan belum berhasil. Coba lagi.',reactionError:true});
   }
  }catch{return fail(503,{message:'Tindakan belum berhasil. Coba lagi.',reactionError:true});}
  redirect(303,'/post/'+params.id);
 },
 comment:async({locals,params,request})=>{
  const user=await locals.verifiedUser();const db=locals.supabase;
  if(!user||!db)redirect(303,'/');
  if(!uuid.test(params.id))error(404,'Postingan tidak tersedia');
  let f:FormData;try{f=await request.formData();}catch{return fail(400,{message:'Formulir tidak valid.'});}
  const photo=photoFromForm(f);if(photo===false)return fail(400,{message:'Pilih foto WebP yang valid (maksimal 400 KB).'});
  const text=String(f.get('body')||'').trim(),body=text||(photo?'📷 Foto belum tersedia':''),operation=String(f.get('operation')||''),parentId=String(f.get('parent')||'')||null;
  const draft={body:text,operation,parentId};
  if(!validOperation(operation)||!body||body.length>4000||(parentId&&!uuid.test(parentId)))return fail(400,{message:'Isi komentar tidak valid (maksimal 4.000 karakter).',draft});
  let id:string;
  try{
   const access=await canWrite(db,user,f.get('terms')==='yes');
   if(access.status!==200)return fail(access.status,{message:access.error,draft,needsTerms:access.needsTerms||false});
   if(photo&&!await checkPhotoQuota(db))return fail(429,{message:'Pengiriman foto dibatasi sementara.',draft});
   const result=await createComment(db,user,{operation,postId:params.id,parentId,body});
   if(!result.id)return fail(result.status||503,{message:result.error,draft});
   id=result.id;
   if(photo){const status=await uploadDiscussionPhoto(db,'comment',id,photo);if(status!==200&&status!==201)return fail(status===409?409:503,{message:'Komentar tersimpan. Periksa foto atau unggah kembali pada komentar yang sama.',draft,existingId:id});}
  }catch{return fail(503,{message:'Belum dapat memastikan pengiriman. Coba lagi dengan draf yang sama.',draft});}
  redirect(303,'/post/'+params.id+'#comment-'+id);
 }
};
