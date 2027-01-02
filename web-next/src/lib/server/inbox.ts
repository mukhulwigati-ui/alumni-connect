import type { SupabaseClient } from '@supabase/supabase-js';
import {school} from '#lib/server/feed.ts';
import {uuid} from '#lib/server/write.ts';
// JS safe integers only: never round a bigint message id to someone else's id.
export function messageId(value:unknown):number|null{
 const text=String(value??'');
 if(!/^\d{1,16}$/.test(text))return null;
 const n=Number(text);return Number.isSafeInteger(n)&&n>0?n:null;
}
export function messageBody(value:FormDataEntryValue|null){
 if(typeof value!=='string')return null;
 const text=value.trim();return text&&text.length<=2000&&!/data:(image|video|audio)\//i.test(text)?text:null;
}
export type Message={id:number;sender_id:string;body:string;created_at:string;deleted_for_all:boolean};
export function rowsToMessages(data:unknown):Message[]|null{
 if(!Array.isArray(data)||data.length>50)return null;
 const rows:Message[]=[];
 for(const row of data){
  const id=messageId(row?.id);
  if(!id||typeof row.sender_id!=='string'||!uuid.test(row.sender_id)||typeof row.body!=='string'||typeof row.created_at!=='string'||!Number.isFinite(Date.parse(row.created_at)))return null;
  rows.push({id,sender_id:row.sender_id,body:row.deleted_for_all===true?'Pesan telah dihapus':row.body,created_at:row.created_at,deleted_for_all:row.deleted_for_all===true});
 }
 return rows;
}
export async function readThread(db:SupabaseClient,peer:string,before:number|null){
 const r=await db.rpc('fam_dm_read',{sid:school,peer,before_id:before});
 if(r.error)return {status:r.error.code==='42501'?404:503,rows:null};
 const rows=rowsToMessages(r.data);
 return {status:rows?200:503,rows};
}
export function safeCount(value:unknown){if(value===null||value===undefined||value==="")return null;const n=Number(value);return Number.isSafeInteger(n)&&n>=0?n:null;}
