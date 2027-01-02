import {json} from '@sveltejs/kit';
import type {RequestHandler} from './$types';
import {readLinkCard} from '#lib/server/link-card.ts';
export const GET:RequestHandler=async({locals,params,url})=>{
 if(url.search)return json({error:'Pratinjau tidak tersedia'},{status:404});
 const user=await locals.verifiedUser(),db=locals.supabase;if(!user||!db)return json({error:'Pratinjau tidak tersedia'},{status:401});
 const r=await readLinkCard(db,user,params.id);
 return r.status===200&&r.card?json(r.card):json({error:'Pratinjau tidak tersedia'},{status:r.status});
};
