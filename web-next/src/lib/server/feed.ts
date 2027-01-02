import type { SupabaseClient, User } from '@supabase/supabase-js';
// Existing FAM school identifier inside the isolated fixture database only.
export const school = '7612b62c-9db4-46a8-8fb2-77be080e25d1';
export const pageSize = 20;
type Row = {id:string; author_id:string; body:string; created_at:string; photo_attached:boolean;is_public:boolean};
export async function loadFeed(db: SupabaseClient,user:User) {
 const [quota,membership] = await Promise.all([
  db.rpc('fam_quota_mode'),
  db.from('memberships').select('display_name,status').eq('user_id',user.id).eq('school_id',school).maybeSingle()
 ]);
 if(quota.error || typeof quota.data !== 'number' || !Number.isInteger(quota.data) || quota.data < 0 || quota.data > 4) return {state:'unavailable' as const};
 if(quota.data >= 4) return {state:'maintenance' as const};
 if(membership.error) return {state:'unavailable' as const};
 if(membership.data?.status!=='approved') return {state:'pending' as const};
 // Strict bounded field/row selection; database authorization remains the primary check.
 const [mediaQuota,posts] = await Promise.all([db.rpc('fam_media_quota_mode',{writing:false}),db.from('posts').select('id,author_id,body,created_at,photo_attached,is_public').eq('school_id',school).order('created_at',{ascending:false}).order('id',{ascending:false}).limit(pageSize)]);
 if(posts.error) return {state:'unavailable' as const};
 const rows = (posts.data || []) as Row[];
 const ids = [...new Set(rows.map(r=>r.author_id))];
 const authors = ids.length ? await db.from('memberships').select('user_id,display_name').eq('school_id',school).eq('status','approved').in('user_id',ids) : {data:[],error:null};
 if(authors.error) return {state:'unavailable' as const};
 const names = new Map(authors.data?.map(a=>[a.user_id,a.display_name]));
 const mediaMode = !mediaQuota.error && typeof mediaQuota.data === 'number' && Number.isInteger(mediaQuota.data) && mediaQuota.data >= 0 && mediaQuota.data <= 4 ? mediaQuota.data : 4;
 return {state:'approved' as const,mediaMode,quotaMode:quota.data,viewerId:user.id,name:membership.data.display_name,posts:rows.map(r=>({id:r.id, body:r.body,created_at:r.created_at,photo_attached:r.photo_attached,is_public:r.is_public,authorId:r.author_id,author:names.get(r.author_id)||'Alumni'}))};
}
