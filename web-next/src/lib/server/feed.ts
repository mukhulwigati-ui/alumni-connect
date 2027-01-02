import type { SupabaseClient, User } from '@supabase/supabase-js';
// Fixed fixture community, not the live FAM database.
export const school = '00000000-0000-4000-8000-000000000010';
export const pageSize = 20;
type Row = {id:string; author_id:string; body:string; created_at:string; photo_attached:boolean};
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
 const posts = await db.from('posts').select('id,author_id,body,created_at,photo_attached').eq('school_id',school).order('created_at',{ascending:false}).order('id',{ascending:false}).limit(pageSize);
 if(posts.error) return {state:'unavailable' as const};
 const rows = (posts.data || []) as Row[];
 const ids = [...new Set(rows.map(r=>r.author_id))];
 const authors = ids.length ? await db.from('memberships').select('user_id,display_name').eq('school_id',school).eq('status','approved').in('user_id',ids) : {data:[],error:null};
 if(authors.error) return {state:'unavailable' as const};
 const names = new Map(authors.data?.map(a=>[a.user_id,a.display_name]));
 return {state:'approved' as const,name:membership.data.display_name,posts:rows.map(r=>({id:r.id, body:r.body,created_at:r.created_at,photo_attached:r.photo_attached,author:names.get(r.author_id)||'Alumni'}))};
}
