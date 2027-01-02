import type {SupabaseClient,User} from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
export const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const opId=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
export const validOperation=(value:string)=>opId.test(value);
export const termsVersion='2026-12-26';

export async function canWrite(db:SupabaseClient,user:User,acceptTerms:boolean){
 const [quota,member]=await Promise.all([
  db.rpc('fam_quota_mode'),
  db.from('memberships').select('display_name,status').eq('school_id',school).eq('user_id',user.id).maybeSingle()
 ]);
 if(quota.error||typeof quota.data!=='number'||!Number.isInteger(quota.data)||quota.data<0||quota.data>4||member.error)return {status:503,error:'Tidak dapat memeriksa akses. Coba lagi.'};
 if(member.data?.status!=='approved')return {status:403,error:'Keanggotaan belum terverifikasi.'};
 if(quota.data>=3)return {status:429,error:'Pengiriman dibatasi sementara untuk menjaga kuota.'};
 const terms=await db.rpc('fam_terms_receipt',{sid:school,version_id:termsVersion,accept_now:acceptTerms});
 if(terms.error)return {status:503,error:'Persetujuan belum dapat diperiksa.'};
 if(terms.data!==true)return {status:428,error:'Setujui ketentuan layanan sebelum mengirim.',needsTerms:true};
 return {status:200};
}
export async function createTextPost(db:SupabaseClient,user:User,input:{operation:string;body:string;isPublic:boolean;poll?:{options:string[];hours:number}|null}){
 const row={school_id:school,body:input.body,is_public:input.isPublic,web_submission_id:input.operation,...(input.poll?{poll_options:input.poll.options,poll_closes_at:new Date(Date.now()+input.poll.hours*3600000).toISOString()}:{})};
 const inserted=await db.from('posts').insert(row).select('id').single();
 if(!inserted.error&&inserted.data?.id)return {id:inserted.data.id};
 if(inserted.error?.code==='23505'){
  // Author/operation scoped. Never retry insert with a different ID, and
  // reject reuse of an operation key with altered content or audience.
  const saved=await db.from('posts').select('id,body,is_public,poll_options,poll_closes_at,created_at,original_post_id,is_repost').eq('school_id',school).eq('author_id',user.id).eq('web_submission_id',input.operation).maybeSingle();
  const p=saved.data;
  const samePoll=input.poll?Array.isArray(p?.poll_options)&&JSON.stringify(p.poll_options)===JSON.stringify(input.poll.options)&&Math.abs(Date.parse(p.poll_closes_at)-Date.parse(p.created_at)-input.poll.hours*3600000)<60000:p?.poll_options==null;
  if(!saved.error&&p&&p.body===input.body&&p.is_public===input.isPublic&&!p.is_repost&&!p.original_post_id&&samePoll)return {id:p.id};
  return {status:409,error:'Pengiriman ini sudah dipakai. Muat ulang sebelum membuat postingan baru.'};
 }
 return {status:503,error:'Belum dapat memastikan postingan terkirim. Coba lagi dengan draf yang sama.'};
}

export async function createComment(db:SupabaseClient,user:User,input:{operation:string;postId:string;parentId:string|null;body:string}){
 const post=await db.from('posts').select('id,author_id,photo_attached').eq('school_id',school).eq('id',input.postId).maybeSingle();
 if(post.error)return {status:503,error:'Tidak dapat memeriksa postingan.'};
 if(!post.data)return {status:404,error:'Postingan tidak tersedia.'};
 if(input.parentId){
  const parent=await db.from('post_comments').select('id,author_id,body').eq('post_id',input.postId).eq('id',input.parentId).maybeSingle();
  if(parent.error)return {status:503,error:'Tidak dapat memeriksa komentar.'};
  if(!parent.data||parent.data.body==='[Komentar dihapus oleh pengelola]')return {status:404,error:'Komentar tidak tersedia.'};
 }
 // Existing Flutter submission-ID contract. RLS and composite FK are the
 // final enforcement of post/parent/school/visibility even if checks race.
 const inserted=await db.from('post_comments').insert({id:input.operation,post_id:input.postId,parent_id:input.parentId,body:input.body}).select('id').single();
 if(!inserted.error&&inserted.data?.id)return {id:inserted.data.id};
 if(inserted.error?.code==='23505'){
  const saved=await db.from('post_comments').select('id,parent_id,body').eq('id',input.operation).eq('post_id',input.postId).eq('author_id',user.id).maybeSingle();
  if(!saved.error&&saved.data&&saved.data.body===input.body&&saved.data.parent_id===input.parentId)return {id:saved.data.id};
  return {status:409,error:'Pengiriman ini sudah dipakai. Muat ulang dahulu.'};
 }
 return {status:503,error:'Belum dapat memastikan komentar terkirim. Coba lagi dengan draf yang sama.'};
}
