import {redirect} from '@sveltejs/kit';
import type {RequestHandler} from './$types';
export const POST:RequestHandler=async({locals,cookies})=>{
 try {await locals.supabase?.auth.signOut({scope:'local'});} finally {
  for(const c of cookies.getAll()) if(c.name==='fam-preview-auth'||c.name.startsWith('fam-preview-auth.')) cookies.delete(c.name,{path:'/'});
 }
 redirect(303,'/');
};
