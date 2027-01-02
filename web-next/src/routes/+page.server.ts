import {linkedPost,memberDestination} from '#lib/server/linked-post.ts';
import { fail, redirect } from '@sveltejs/kit';
import type { Actions, PageServerLoad } from './$types';
export const load: PageServerLoad = async ({locals,url}) => {
 const user=await locals.verifiedUser(),target=linkedPost(url);
 if(user&&locals.supabase)redirect(303,await memberDestination(locals.supabase,user,target));
 return { enabled:Boolean(locals.supabase),linked:Boolean(target) };
};
export const actions: Actions = {
 default: async ({request, locals,url}) => {
  if (!locals.supabase) return fail(503, {message:'Pratinjau lokal belum aktif.'});
  const data = await request.formData();
  const email = String(data.get('email') || '').trim();
  const password = String(data.get('password') || '');
  const operation=String(data.get('operation')||'login');
  if(!['login','signup','resend','recover'].includes(operation))return fail(400,{message:'Permintaan tidak valid.'});
  const current=await locals.verifiedUser();
  if(current)redirect(303,await memberDestination(locals.supabase,current,linkedPost(url)));
  // This first candidate uses synthetic users only. Never collect real credentials.
  if (!email.endsWith('@example.invalid') || email.length > 254 || (['login','signup'].includes(operation)&&(!password || password.length > 256))) return fail(400,{message:'Gunakan akun pengujian sintetis saja.'});
  const guidance='Jika email dapat digunakan, periksa kotak masuk dan spam untuk tautan terbaru. Ini hanya simulasi, tidak ada email sungguhan.';
  if(operation==='signup'&&password.length<10)return fail(400,{message:'Kata sandi minimal 10 karakter.'});
  if(operation!=='login'){
   // Redirect only to this loopback preview; never accept a target supplied by a form.
   const emailRedirectTo=url.origin+'/auth/confirm?purpose='+(operation==='recover'?'recovery':'signup');
   try{
    const auth=locals.supabase.auth;
    if(operation==='signup'){
     const result=await auth.signUp({email,password,options:{emailRedirectTo}});
     if(result.error&&!['user_already_exists','email_exists'].includes(result.error.code||''))return fail(400,{message:'Permintaan belum berhasil. Coba lagi nanti.'});
     // Email verification remains required; an unexpected immediate session is not trusted.
     if(result.data.session){await auth.signOut({scope:'local'});return fail(409,{message:'Konfirmasi email masih diperlukan.'});}
    }else if(operation==='resend'){
     const result=await auth.resend({type:'signup',email,options:{emailRedirectTo}});
     if(result.error&&!['user_not_found','user_already_exists','email_exists','email_not_confirmed'].includes(result.error.code||''))return fail(429,{message:'Permintaan belum berhasil. Coba lagi nanti.'});
    }else{
     const result=await auth.resetPasswordForEmail(email,{redirectTo:emailRedirectTo});
     if(result.error&&!['user_not_found'].includes(result.error.code||''))return fail(429,{message:'Permintaan belum berhasil. Coba lagi nanti.'});
    }
    return {message:guidance};
   }catch{return fail(503,{message:'Layanan tidak dapat dihubungi. Coba lagi.'});}
  }
  let destination='/feed';
  try {
   const { error, data: auth } = await locals.supabase.auth.signInWithPassword({email,password});
   if (error || !auth.user || !auth.session) return fail(401, {message:'Email atau kata sandi pengujian tidak sesuai.'});
   destination=await memberDestination(locals.supabase,auth.user,linkedPost(url));
  } catch { return fail(503,{message:'Layanan tidak dapat dihubungi. Coba lagi.'}); }
  redirect(303,destination);
 }
};
