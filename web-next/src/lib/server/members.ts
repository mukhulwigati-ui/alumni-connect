import type {SupabaseClient,User} from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
export const memberFields='user_id,display_name,nickname,mention_handle,graduation_year,cohort_number,city,profession,bio,pinned_post_id';
export const profileFields='user_id,display_name,nickname,mention_handle,graduation_year,cohort_number,city,profession,bio,pinned_post_id,gender,whatsapp_number';
export const listFields='user_id,display_name,mention_handle,graduation_year,cohort_number,city,profession';
export const postFields='id,body,created_at,photo_attached,is_public,is_repost,original_post_id,poll_options,poll_closes_at,view_count';
export const safeRole=(value:unknown)=>value==='super_admin'?'Super Admin':value==='admin'?'Admin':value==='moderator'?'Moderator':null;

export async function approvedAccess(db:SupabaseClient,user:User){
 const [quota,member]=await Promise.all([db.rpc('fam_quota_mode'),db.from('memberships').select('display_name,status').eq('school_id',school).eq('user_id',user.id).maybeSingle()]);
 if(quota.error||member.error||typeof quota.data!=='number'||!Number.isInteger(quota.data)||quota.data<0||quota.data>4)return {status:503,quota:4};
 if(quota.data>=4)return {status:503,quota:4};
 if(member.data?.status!=='approved')return {status:403,quota:quota.data};
 return {status:200,quota:quota.data};
}
export function directoryFilter(input:string,type:string){
 const term=input.trim();
 if(!['all','cohort','graduation'].includes(type)||term.length>80||/\p{Cc}/u.test(term))return null;
 if(type==='cohort'||type==='graduation'){
  const n=/^\d{1,4}$/.test(term)?Number(term):0;
  if(type==='cohort'&&(n<1||n>999)||type==='graduation'&&(n<1900||n>2100))return null;
  return {term,type,number:n};
 }
 if(term.startsWith('@')){
  const handle=term.slice(1).toLowerCase();
  return /^[a-z0-9_]{3,30}$/.test(handle)?{term,type,handle}:null;
 }
 const safe=term.replace(/[^\p{L}\p{N} ]/gu,' ').trim();
 if(term&&!safe)return null;
 const n=/^\d{1,4}$/.test(term)?Number(term):0;
 const parts=safe?['display_name.ilike.%'+safe+'%','city.ilike.%'+safe+'%','profession.ilike.%'+safe+'%']:[];
 if(/^[a-z0-9_]{3,30}$/.test(term.toLowerCase())&&!term.startsWith('@'))parts.push('mention_handle.eq.'+term.toLowerCase());
 if(n>=1900&&n<=2100)parts.push('graduation_year.eq.'+n);
 if(n>=1&&n<=999)parts.push('cohort_number.eq.'+n);
 return {term,type,or:parts.join(',')};
}

// Existing Storage batch signing API is used only to determine which RLS-visible
// paths exist; no signed URL or token is serialized to the browser. The image
// itself is reauthorized by private Storage on each same-origin proxy request.
// A failed availability batch does not suppress all images.
export async function availableProfileMedia(db:SupabaseClient,paths:string[]){
 if(!paths.length)return new Set<string>();
 try{
  const result=await db.storage.from('fam-avatars').createSignedUrls(paths,60);
  if(result.error||!result.data)return null;
  return new Set(result.data.filter(row=>!row.error&&row.path&&row.signedURL).map(row=>row.path!));
 }catch{return null;}
}
