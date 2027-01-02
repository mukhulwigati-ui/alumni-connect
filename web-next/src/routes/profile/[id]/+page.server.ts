import {setMemberPreference,reportMemberProfile} from '#lib/server/safety.ts';
import {error,redirect,fail} from '@sveltejs/kit';
import type {PageServerLoad,Actions} from './$types';
import {school} from '#lib/server/feed.ts';
import {approvedAccess,profileFields,postFields,safeRole,availableProfileMedia} from '#lib/server/members.ts';
import {count,loadExtras,votePoll} from '#lib/server/interactions.ts';
import {profileDiscussion} from '#lib/server/profile-discussion.ts';
import {photoFromForm,checkPhotoQuota,uploadDiscussionPhoto} from '#lib/server/discussion-photo.ts';
import {uuid,termsVersion,canWrite,validOperation,createComment} from '#lib/server/write.ts';
const pageSize=20;
export const load:PageServerLoad=async({locals,params,url})=>{
 const user=await locals.verifiedUser(),db=locals.supabase;
 if(!user||!db)redirect(303,'/');
 if(!uuid.test(params.id))error(404,'Profil tidak tersedia');
 const access=await approvedAccess(db,user);
 if(access.status!==200)error(access.status===403?404:503,'Profil tidak tersedia');
 const profile=await db.from('memberships').select(profileFields).eq('school_id',school).eq('user_id',params.id).eq('status','approved').maybeSingle();
 if(profile.error)error(503,'Profil belum dapat dimuat');
 if(!profile.data)error(404,'Profil tidak tersedia');
 const rawPage=url.searchParams.get('page')||'0';const page=/^\d{1,3}$/.test(rawPage)?Number(rawPage):-1;
 if(page<0||page>500)error(400,'Halaman tidak valid');
 const tab=url.searchParams.get('tab')||'posts';if(!['posts','media','reposts'].includes(tab))error(400,'Tab tidak valid');
 const p=profile.data;
 const pin=p.pinned_post_id&&uuid.test(p.pinned_post_id)?p.pinned_post_id:null;
 let query=db.from('posts').select(postFields).eq('school_id',school).eq('author_id',params.id);
 if(tab==='media')query=query.eq('photo_attached',true);
 else query=query.eq('is_repost',tab==='reposts');
 if(pin&&tab!=='reposts')query=query.neq('id',pin);
 const [posts,pinned,role,media,available,preference]=await Promise.all([
  query.order('created_at',{ascending:false}).order('id',{ascending:false}).range(page*pageSize,page*pageSize+pageSize),
  pin&&page===0&&tab!=='reposts'?db.from('posts').select(postFields).eq('id',pin).eq('school_id',school).eq('author_id',params.id).eq('is_repost',false).maybeSingle():Promise.resolve({data:null,error:null}),
  db.rpc('fam_profile_management_badge',{sid:school,target_id:params.id}),
  db.rpc('fam_media_quota_mode',{writing:false}),availableProfileMedia(db,[params.id+'/avatar',params.id+'/banner']),
  user.id!==params.id?db.from('member_preferences').select('kind').eq('school_id',school).eq('user_id',user.id).eq('target_id',params.id).eq('kind','mute').maybeSingle():Promise.resolve({data:null,error:null})
 ]);
 if(posts.error||pinned.error)error(503,'Postingan profil belum dapat dimuat');
 const discussionId=url.searchParams.get('discussion');
 let discussion=null;
 if(discussionId){
  const r=await profileDiscussion(db,user,params.id,discussionId,url.searchParams.get('before'),url.searchParams.get('key'));
  if(r.status!==200)error(r.status,'Diskusi tidak tersedia.');
  discussion=r;
 }
 const pagePosts=(posts.data||[]).slice(0,pageSize),extra=await loadExtras(db,[...pagePosts,...(pinned.data?[pinned.data]:[])]);
 const present=(x:any)=>({id:x.id,views:count(x.view_count),body:x.body,created_at:x.created_at,photo_attached:x.photo_attached,is_public:x.is_public,is_repost:x.is_repost,...extra[x.id]});
 return {discussion,profile:p,muted:!preference.error&&preference.data?.kind==='mute',hasAvatar:available?available.has(params.id+'/avatar'):undefined,hasBanner:available?available.has(params.id+'/banner'):undefined,own:user.id===params.id,role:role.error?null:safeRole(role.data),pin:pinned.data?present(pinned.data):null,posts:pagePosts.map(present),tab,page,more:(posts.data||[]).length>pageSize,quota:access.quota,mediaMode:media.error||typeof media.data!=='number'?4:media.data};
};
function optionalNumber(value:string,min:number,max:number){
 if(!value)return null;
 if(!/^\d{1,4}$/.test(value)||Number(value)<min||Number(value)>max)throw Error('Invalid number');
 return Number(value);
}
function whatsapp(value:string){
 if(!value)return null;
 let normalized=value.replace(/[\s().-]/g,'');
 if(normalized.startsWith('0'))normalized='+62'+normalized.slice(1);
 else if(normalized.startsWith('62'))normalized='+'+normalized;
 if(!/^\+[1-9]\d{7,14}$/.test(normalized))throw Error('Invalid contact');
 return normalized;
}
export const actions:Actions={
 safety:async({locals,params,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),kind=String(f.get('kind')||''),confirmed=f.get('confirm')==='yes';
  if(kind==='report'){
   const r=await reportMemberProfile(db,user,params.id,String(f.get('reason')||''),confirmed);
   if(r.status!==200)return fail(r.status,{message:r.message,safetyError:true});
   return {message:r.message,safetySuccess:true};
  }
  const r=await setMemberPreference(db,user,params.id,kind,confirmed);
  if(r.status!==200)return fail(r.status,{message:r.message,safetyError:true});
  if(kind==='block')redirect(303,'/inbox/preferences');
  return {message:'Postingan, notifikasi, dan obrolan alumni ini dibisukan. Anda dapat membatalkan mute di preferensi.',safetySuccess:true};
 },

 vote:async({locals,params,request,url})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),id=String(f.get('postId')||'');
  if(!uuid.test(id)||!uuid.test(params.id))return fail(400,{message:'Postingan tidak valid.'});
  const post=await db.from('posts').select('id').eq('school_id',school).eq('author_id',params.id).eq('id',id).maybeSingle();
  if(post.error||!post.data)return fail(404,{message:'Postingan tidak tersedia.'});
  const r=await votePoll(db,user,id,Number(f.get('choice')));if(r.status!==200)return fail(r.status,{message:r.message});
  const tab=url.searchParams.get('tab')||'posts',page=url.searchParams.get('page')||'0';
  redirect(303,'/profile/'+params.id+'?'+new URLSearchParams({tab:['posts','media','reposts'].includes(tab)?tab:'posts',page:/^\d{1,3}$/.test(page)?page:'0'})+'#profile-post-'+id);
 },

 inlineComment:async({locals,params,request,url})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)redirect(303,'/');
  const f=await request.formData(),postId=String(f.get('postId')||''),parentId=String(f.get('parent')||'')||null,operation=String(f.get('operation')||''),text=String(f.get('body')||'').trim();
  const photo=photoFromForm(f),body=text||(photo?'📷 Foto belum tersedia':'');
  const draft={postId,parentId,operation,body:text};
  const reject=(status:number,message:string,needsTerms=false)=>fail(status,{message,inlineError:true,inlineDraft:draft,needsTerms});
  if(photo===false||!uuid.test(params.id)||!uuid.test(postId)||!validOperation(operation)||!body||body.length>4000||parentId&&!uuid.test(parentId))return reject(400,'Isi komentar tidak valid.');
  const access=await canWrite(db,user,f.get('terms')==='yes');if(access.status!==200)return reject(access.status,access.error||'Akses ditolak.',access.needsTerms||false);
  const post=await db.from('posts').select('id').eq('school_id',school).eq('author_id',params.id).eq('id',postId).maybeSingle();
  if(post.error||!post.data)return reject(404,'Postingan profil tidak tersedia.');
  if(photo&&!await checkPhotoQuota(db))return reject(429,'Pengiriman foto dibatasi sementara.');
  const r=await createComment(db,user,{operation,postId,parentId,body});
  if(!r.id)return reject(r.status||503,r.error||'Komentar belum terkonfirmasi.');
  if(photo){const status=await uploadDiscussionPhoto(db,'comment',r.id,photo);if(status!==200&&status!==201)return reject(status===409?409:503,'Komentar tersimpan. Foto belum terkonfirmasi. Periksa sebelum mengirim ulang.');}
  const tab=url.searchParams.get('tab')||'posts',page=url.searchParams.get('page')||'0';
  const query=new URLSearchParams({tab:['posts','media','reposts'].includes(tab)?tab:'posts',page:/^\d{1,3}$/.test(page)?page:'0',discussion:postId});
  redirect(303,'/profile/'+params.id+'?'+query+'#inline-comment-'+r.id);
 },

 edit:async({locals,params,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;
  if(!user||!db)redirect(303,'/');
  if(user.id!==params.id)return fail(403,{message:'Anda hanya dapat mengedit profil sendiri.',editError:true});
  const f=await request.formData();const field=(key:string)=>String(f.get(key)||'').trim();
  const draft={display_name:field('display_name'),nickname:field('nickname'),mention_handle:field('mention_handle').toLowerCase(),bio:field('bio'),city:field('city'),profession:field('profession'),cohort_number:field('cohort_number'),graduation_year:field('graduation_year'),gender:field('gender'),whatsapp_number:field('whatsapp_number')};
  const reject=(status:number,message:string,needsTerms=false)=>fail(status,{message,editError:true,draft,needsTerms});
  if(draft.display_name.length<2||draft.display_name.length>100||draft.nickname.length>80||!/^([a-z0-9_]{3,30})$/.test(draft.mention_handle)||draft.bio.length>160||draft.city.length>100||draft.profession.length>100||!['','male','female','other'].includes(draft.gender))return reject(400,'Periksa nama, username dan panjang isi profil.');
  let updates;
  try{updates={...draft,nickname:draft.nickname||null,cohort_number:optionalNumber(draft.cohort_number,1,999),graduation_year:optionalNumber(draft.graduation_year,1900,new Date().getFullYear()),gender:draft.gender||null,whatsapp_number:whatsapp(draft.whatsapp_number)};}
  catch{return reject(400,'Periksa angkatan, tahun kelulusan atau WhatsApp.');}
  const access=await approvedAccess(db,user);if(access.status!==200)return reject(access.status,'Profil belum dapat diperbarui.');
  const terms=await db.rpc('fam_terms_receipt',{sid:school,version_id:termsVersion,accept_now:f.get('terms')==='yes'});
  if(terms.error)return reject(503,'Ketentuan belum dapat diperiksa.');
  if(terms.data!==true)return reject(428,'Setujui ketentuan layanan terlebih dahulu.',true);
  // Whitelisted columns only; identity, school, status, role, pin cannot be changed.
  const saved=await db.from('memberships').update(updates).eq('school_id',school).eq('user_id',user.id).eq('status','approved').select('user_id').maybeSingle();
  if(saved.error?.code==='23505')return reject(409,'Username sudah dipakai. Pilih username lain.');
  if(saved.error||saved.data?.user_id!==user.id)return reject(503,'Perubahan belum dapat dipastikan.');
  redirect(303,'/profile/'+user.id);
 },
 pin:async({locals,params,request})=>{
  const user=await locals.verifiedUser(),db=locals.supabase;
  if(!user||!db)redirect(303,'/');
  if(user.id!==params.id)return fail(403,{message:'Sematan hanya dapat diubah oleh pemilik profil.'});
  const f=await request.formData(),id=String(f.get('id')||'');
  if(id&&!uuid.test(id))return fail(400,{message:'Postingan tidak valid.'});
  const access=await approvedAccess(db,user);if(access.status!==200)return fail(access.status,{message:'Profil belum dapat diperbarui.'});
  if(id&&access.quota>=3)return fail(429,{message:'Sematan dibatasi sementara.'});
  const result=await db.rpc('fam_set_pinned_post',{sid:school,pid:id||null});
  if(result.error||result.data!==(id||null))return fail(403,{message:'Postingan tidak dapat disematkan.'});
  redirect(303,'/profile/'+user.id);
 }
};
