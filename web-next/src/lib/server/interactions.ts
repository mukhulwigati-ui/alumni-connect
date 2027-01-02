import type {SupabaseClient,User} from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
import {uuid,canWrite,validOperation} from '#lib/server/write.ts';
export const extraFields='original_post_id,is_repost,poll_options,poll_closes_at';
export type Poll={options:string[];ends:string;closed:boolean;total:number;selected:number|null;counts:number[]|null;ready:boolean};
export type Original={id:string;body:string;authorId:string;author:string;photo_attached:boolean};
type Row={id:string;original_post_id?:string|null;is_repost?:boolean;poll_options?:unknown;poll_closes_at?:unknown};
export type Extras={original:Original|null;reference:boolean;poll:Poll|null};
export function parsePoll(f:FormData){
 const options=[1,2,3,4].map(i=>String(f.get('option'+i)||'').trim()).filter(Boolean);
 if(!options.length)return null;
 const hours=Number(f.get('pollHours')||24);
 if(options.length<2||options.some(x=>x.length>60)||new Set(options.map(x=>x.toLowerCase())).size!==options.length||![1,24,72,168].includes(hours))return false;
 return {options,hours};
}
export const count=(v:unknown)=>{const n=typeof v==='number'?v:typeof v==='string'&&/^\d{1,15}$/.test(v)?Number(v):0;return Number.isSafeInteger(n)&&n>=0?n:0;};
export async function loadExtras(db:SupabaseClient,rows:Row[]){
 if(rows.length>30)throw Error('Interaction page too large');
 const originalIds=[...new Set(rows.map(r=>r.original_post_id).filter((id):id is string=>typeof id==='string'&&uuid.test(id)))];
 const pollRows=rows.filter(r=>Array.isArray(r.poll_options)&&r.poll_options.length>=2&&r.poll_options.length<=4&&r.poll_options.every(x=>typeof x==='string')&&typeof r.poll_closes_at==='string'&&Number.isFinite(Date.parse(r.poll_closes_at)));
 const [originals,polls]=await Promise.all([
  originalIds.length?db.from('posts').select('id,body,author_id,photo_attached').eq('school_id',school).eq('is_repost',false).in('id',originalIds).limit(30):{data:[],error:null},
  pollRows.length?db.rpc('fam_poll_results',{ids:pollRows.map(r=>r.id)}):{data:[],error:null}
 ]);
 const found=originals.error?[]:originals.data||[];
 const authorIds=[...new Set(found.map(r=>r.author_id))];
 const authors=authorIds.length?await db.from('memberships').select('user_id,display_name').eq('school_id',school).eq('status','approved').in('user_id',authorIds):{data:[],error:null};
 const names=new Map(authors.error?[]:authors.data?.map(r=>[r.user_id,r.display_name]));
 const references=new Map<string,Original>(found.map(r=>[String(r.id),{id:String(r.id),body:String(r.body),authorId:String(r.author_id),author:String(names.get(r.author_id)||'Alumni'),photo_attached:r.photo_attached===true}]));
 const results=new Map<string,Poll>();
 for(const r of pollRows){
  const options=r.poll_options as string[],ends=String(r.poll_closes_at),closed=Date.parse(ends)<=Date.now(),counts=options.map(()=>0);
  let selected:number|null=null;
  if(!polls.error&&Array.isArray(polls.data))for(const result of polls.data.filter(x=>x.post_id===r.id)){
   const choice=Number(result.choice);if(!Number.isInteger(choice)||choice<1||choice>options.length)continue;
   counts[choice-1]=count(result.total);if(result.selected===true)selected=choice;
  }
  const ready=!polls.error&&Array.isArray(polls.data);
  results.set(r.id,{options,ends,closed,total:counts.reduce((a,b)=>a+b,0),selected,counts:ready&&(closed||selected!==null)?counts:null,ready});
 }
 return Object.fromEntries(rows.map(r=>[r.id,{original:r.original_post_id?references.get(r.original_post_id)||null:null,reference:Boolean(r.original_post_id||r.is_repost),poll:results.get(r.id)||null} satisfies Extras]));
}
export async function votePoll(db:SupabaseClient,user:User,id:string,choice:number){
 if(!uuid.test(id)||!Number.isInteger(choice)||choice<1||choice>4)return {status:400,message:'Pilihan tidak valid.'};
 const post=await db.from('posts').select('id,poll_options,poll_closes_at').eq('school_id',school).eq('id',id).maybeSingle();
 if(post.error||!post.data)return {status:404,message:'Polling tidak tersedia.'};
 if(!Array.isArray(post.data.poll_options)||choice>post.data.poll_options.length)return {status:400,message:'Pilihan tidak valid.'};
 const quota=await db.rpc('fam_quota_mode');
 if(quota.error||typeof quota.data!=='number'||!Number.isInteger(quota.data)||quota.data<0||quota.data>4)return {status:503,message:'Kuota belum dapat diperiksa.'};
 if(quota.data>=3)return {status:429,message:'Voting dibatasi sementara.'};
 const existing=await db.rpc('fam_poll_results',{ids:[id]});
 if(existing.error||!Array.isArray(existing.data))return {status:503,message:'Hasil belum dapat diperiksa.'};
 if(existing.data.some(r=>r.post_id===id&&r.selected===true))return {status:200,message:'Anda sudah memilih.'};
 if(!Number.isFinite(Date.parse(post.data.poll_closes_at))||Date.parse(post.data.poll_closes_at)<=Date.now())return {status:409,message:'Polling sudah berakhir.'};
 const r=await db.from('post_poll_votes').insert({post_id:id,choice});
 if(r.error&&r.error.code!=='23505')return {status:r.error.code==='42501'?403:409,message:'Pilihan belum tersimpan atau polling sudah ditutup.'};
 return {status:200,message:'Suara tersimpan.'};
}
export async function createReference(db:SupabaseClient,user:User,sourceId:string,operation:string,kind:string,body:string,terms:boolean){
 if(!uuid.test(sourceId)||!validOperation(operation)||!['repost','quote'].includes(kind)||kind==='quote'&&(!body||body.length>2000||body.startsWith('[UMKM FAM]')))return {status:400,message:'Isi kutipan tidak valid.'};
 const access=await canWrite(db,user,terms);if(access.status!==200)return {status:access.status,message:access.error,needsTerms:access.needsTerms};
 const source=await db.from('posts').select('id,is_repost,original_post_id').eq('school_id',school).eq('id',sourceId).maybeSingle();
 if(source.error||!source.data)return {status:404,message:'Postingan asli tidak tersedia.'};
 const target=source.data.is_repost?source.data.original_post_id:source.data.id;
 if(!target||!uuid.test(target))return {status:404,message:'Postingan asli tidak tersedia.'};
 const visible=await db.from('posts').select('id').eq('school_id',school).eq('is_repost',false).eq('id',target).maybeSingle();
 if(visible.error||!visible.data)return {status:404,message:'Postingan asli tidak tersedia.'};
 const isRepost=kind==='repost',content=isRepost?'':body;
 const r=await db.from('posts').insert({school_id:school,body:content,original_post_id:target,is_repost:isRepost,is_public:false,web_submission_id:operation}).select('id').single();
 if(!r.error&&r.data?.id)return {status:200,id:r.data.id};
 if(r.error?.code==='23505'){
  const replay=await db.from('posts').select('id,body,original_post_id,is_repost').eq('school_id',school).eq('author_id',user.id).eq('web_submission_id',operation).maybeSingle();
  if(!replay.error&&replay.data){
   return replay.data.body===content&&replay.data.original_post_id===target&&replay.data.is_repost===isRepost?{status:200,id:replay.data.id}:{status:409,message:'Pengiriman sudah digunakan untuk isi lain.'};
  }
  if(isRepost){
   const previous=await db.from('posts').select('id').eq('school_id',school).eq('author_id',user.id).eq('original_post_id',target).eq('is_repost',true).maybeSingle();
   if(!previous.error&&previous.data?.id)return {status:200,id:previous.data.id};
  }
  return {status:409,message:'Pengiriman sudah dipakai. Muat ulang.'};
 }
 return {status:503,message:'Pengiriman belum terkonfirmasi. Periksa sebelum mencoba lagi.'};
}

export async function setReaction(db:SupabaseClient,user:User,id:string,kind:string,desired:string){
 if(!uuid.test(id)||!['like','bookmark'].includes(kind)||!['yes','no'].includes(desired))return {status:400,message:'Pilihan tidak valid.'};
 const post=await db.from('posts').select('id').eq('school_id',school).eq('id',id).maybeSingle();
 if(post.error)return {status:503,message:'Postingan belum dapat diperiksa.'};
 if(!post.data)return {status:404,message:'Postingan tidak tersedia.'};
 const table=kind==='like'?'post_likes':'post_bookmarks';
 if(desired==='yes'){
  const quota=await db.rpc('fam_quota_mode');
  if(quota.error||typeof quota.data!=='number'||!Number.isInteger(quota.data)||quota.data<0||quota.data>4)return {status:503,message:'Kuota belum dapat diperiksa.'};
  if(quota.data>=3)return {status:429,message:'Pengiriman dibatasi sementara untuk menjaga kuota.'};
  const inserted=await db.from(table).insert({post_id:id});
  if(inserted.error&&inserted.error.code!=='23505')return {status:503,message:'Tindakan belum berhasil.'};
 }else{
  const removed=await db.from(table).delete().eq('user_id',user.id).eq('post_id',id);
  if(removed.error)return {status:503,message:'Tindakan belum berhasil.'};
 }
 return {status:200,message:'Tersimpan.'};
}
