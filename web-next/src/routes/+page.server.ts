import { fail, redirect } from '@sveltejs/kit';
import type { Actions, PageServerLoad } from './$types';
export const load: PageServerLoad = async ({locals,url}) => {
 if (await locals.verifiedUser()) redirect(303, '/feed');
 return { enabled: Boolean(locals.supabase), linked: Boolean(url.searchParams.get('post') || url.searchParams.get('status')) };
};
export const actions: Actions = {
 default: async ({request, locals}) => {
  if (!locals.supabase) return fail(503, {message:'Pratinjau lokal belum aktif.'});
  const data = await request.formData();
  const email = String(data.get('email') || '').trim();
  const password = String(data.get('password') || '');
  // This first candidate uses synthetic users only. Never collect real credentials.
  if (!email.endsWith('@example.invalid') || email.length > 254 || !password || password.length > 256) return fail(400,{message:'Gunakan akun pengujian sintetis saja.'});
  try {
   const { error, data: auth } = await locals.supabase.auth.signInWithPassword({email,password});
   if (error || !auth.user || !auth.session) return fail(401, {message:'Email atau kata sandi pengujian tidak sesuai.'});
  } catch { return fail(503,{message:'Layanan tidak dapat dihubungi. Coba lagi.'}); }
  redirect(303, '/feed');
 }
};
