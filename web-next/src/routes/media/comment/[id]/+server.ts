import type {RequestHandler} from './$types';
import {readDiscussionPhoto,handleDiscussionUpload,unavailablePhoto} from '#lib/server/discussion-photo.ts';
export const HEAD:RequestHandler=()=>unavailablePhoto(405);
export const GET:RequestHandler=({locals,params})=>readDiscussionPhoto(locals.supabase,'comment',params.id);
export const PUT:RequestHandler=async({locals,params,url,request})=>handleDiscussionUpload(locals.supabase,await locals.verifiedUser(),'comment',params.id,url,request);
