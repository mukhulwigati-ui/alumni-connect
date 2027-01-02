export type TextPart={kind:'text'|'mention'|'link';text:string;href?:string};
export function linkedText(body:string):TextPart[]{
 const parts:TextPart[]=[];let offset=0;
 const pattern=/https?:\/\/[^\s<>"']+|www\.[^\s<>"']+|(?<![\p{L}\p{N}_@])@[a-z0-9_]{3,30}(?![\p{L}\p{N}_])/giu;
 for(const match of body.matchAll(pattern)){
  const start=match.index??0,raw=match[0];
  if(start>offset)parts.push({kind:'text',text:body.slice(offset,start)});
  if(raw.startsWith('@'))parts.push({kind:'mention',text:raw});
  else{
   const clean=raw.replace(/[.,!?;:)\]]+$/,'');
   let url:URL|null=null;
   try{url=new URL(/^www\./i.test(clean)?'https://'+clean:clean);}catch{}
   if(url&&clean.length<=2048&&!/[\\\x00-\x20]/.test(clean)&&['http:','https:'].includes(url.protocol)&&url.hostname&&!url.username&&!url.password){
    parts.push({kind:'link',text:clean,href:url.href});
    if(clean.length<raw.length)parts.push({kind:'text',text:raw.slice(clean.length)});
   }else parts.push({kind:'text',text:raw});
  }
  offset=start+raw.length;
 }
 if(offset<body.length)parts.push({kind:'text',text:body.slice(offset)});
 return parts;
}
// Mirror the existing Worker's public-only input restrictions. Worker still
// independently revalidates; parity tests compare both implementations.
const blockedHosts=new Set(['famedia.web.id','fam-media-api.mukhulwigati.workers.dev','youtu.be','youtube.com','www.youtube.com','m.youtube.com','music.youtube.com']);
export function publicPreviewTarget(body:string):URL|null{
 for(const match of body.matchAll(/https:\/\/[^\s<>"']+/gi)){
  const raw=match[0].replace(/[.,;!?)\]]+$/,'');
  if(raw.length>2048||/[\s\\]/.test(raw))continue;
  let url:URL;try{url=new URL(raw);}catch{continue;}
  const host=url.hostname;
  if(url.protocol!=='https:'||url.username||url.password||url.port||url.search||url.hash||
     host.length>253||!/^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(host)||
     /.(?:local|localhost|internal|invalid|test|example|onion)$/.test(host)||blockedHosts.has(host)||host.endsWith('.famedia.web.id')||
     /(?:^|\.)(?:supabase\.co|workers\.dev|pages\.dev)$/.test(host))continue;
  let path:string;try{path=decodeURIComponent(url.pathname);}catch{continue;}
  if(/(?:^|\/)(?:auth|login|signin|sign-in|oauth|callback|reset|recover|password|verify|activate|invite|checkout|payment|token|admin)(?:\/|$)/i.test(path)||
     /[\x00-\x20\\?#]/.test(path)||/[A-Za-z0-9_-]{64,}/.test(path))continue;
  return url;
 }
 return null;
}
export const likelyCard=(body:string)=>!!publicPreviewTarget(body)&&!body.match(/https:\/\/(?:www\.|m\.|music\.)?(?:youtu\.be|youtube\.com)\//i);
