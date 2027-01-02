import {uuid} from '#lib/server/write.ts';
import {safeNotificationCount} from '#lib/notifications.ts';
export type Notice={kind:'reply'|'mention'|'registration';id:string;postId:string|null;commentId:string|null;actor:string|null;snippet:string|null;registration:string|null;created:string;read:boolean};
export function notificationData(value:unknown){
 if(!value||typeof value!=='object')return null;
 const v=value as Record<string,unknown>;
 if(!Array.isArray(v.rows)||v.rows.length>30||typeof v.more!=='boolean')return null;
 const rows:Notice[]=[];
 for(const r of v.rows){
  if(!r||!['reply','mention','registration'].includes(r.kind)||!uuid.test(String(r.id))||typeof r.created_at!=='string'||!Number.isFinite(Date.parse(r.created_at)))return null;
  const reg=r.kind==='registration';
  if(!reg&&!uuid.test(String(r.post_id)))return null;
  if(reg&&!['pending','approved'].includes(r.registration_status))return null;
  if(r.comment_id!=null&&!uuid.test(String(r.comment_id)))return null;
  rows.push({kind:r.kind,id:r.id,postId:reg?null:r.post_id,commentId:reg?null:r.comment_id??null,actor:reg?null:typeof r.actor==='string'?r.actor.slice(0,100):'Alumni',snippet:r.kind==='reply'&&typeof r.snippet==='string'?r.snippet.slice(0,240):null,registration:reg?r.registration_status:null,created:r.created_at,read:r.read_at!=null});
 }
 return {rows,more:v.more,unread:safeNotificationCount(v.unread),inbox:safeNotificationCount(v.inbox)};
}
