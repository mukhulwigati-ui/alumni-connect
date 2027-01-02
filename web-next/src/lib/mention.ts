export function mentionSearchTerm(input:string){
 const term=input.trim().replace(/^@/,'');
 return term.length>=2&&term.length<=40&&/^[\p{L}\p{N}_ ]+$/u.test(term)?term:null;
}
export const validMentionHandle=(handle:unknown):handle is string=>typeof handle==='string'&&/^[a-z0-9_]{3,30}$/.test(handle);
export function insertMention(value:string,start:number,end:number,handle:unknown,maxLength:number){
 if(!validMentionHandle(handle)||!Number.isInteger(start)||!Number.isInteger(end)||start<0||end<start||end>value.length)return null;
 const text=(start>0&&!/\s/u.test(value[start-1])?' ':'')+'@'+handle+' ';
 const next=value.slice(0,start)+text+value.slice(end);
 return next.length<=maxLength?{value:next,caret:start+text.length}:null;
}
