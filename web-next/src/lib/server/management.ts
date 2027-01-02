import type {SupabaseClient,User} from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
import {approvedAccess} from '#lib/server/members.ts';
import type {Role} from '#lib/management.ts';
export * from '#lib/management.ts';
export async function adminAccess(db:SupabaseClient,user:User){
 const [access,result]=await Promise.all([approvedAccess(db,user),db.rpc('fam_management_role',{sid:school})]);
 if(access.status!==200)return {status:access.status};
 if(result.error)return {status:503};
 const role=result.data;
 if(role!=='super_admin'&&role!=='admin'&&role!=='moderator')return {status:403};
 return {status:200,role:role as Role,quota:access.quota};
}
