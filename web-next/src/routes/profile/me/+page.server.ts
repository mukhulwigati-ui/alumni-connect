import {redirect} from '@sveltejs/kit';
import type {PageServerLoad} from './$types';
export const load:PageServerLoad=async({locals})=>{
 const user=await locals.verifiedUser();if(!user)redirect(303,'/');
 redirect(303,'/profile/'+user.id);
};
