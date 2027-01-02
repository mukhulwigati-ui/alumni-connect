// Canonical, bounded URLs only; never forward arbitrary host/query/path to an iframe.
const hosts=new Set(['youtu.be','youtube.com','www.youtube.com','m.youtube.com','music.youtube.com']);
export const validYoutubeId=(id:string)=>/^[A-Za-z0-9_-]{11}$/.test(id);
export function youtubeVideoId(body:string):string|null{
 for(const match of body.matchAll(/https:\/\/[^\s<>"']+/gi)){
  const raw=match[0].replace(/[.,;!?)\]]+$/,'');
  if(raw.length>2048||/[\\\x00-\x20]/.test(raw))continue;
  const authority=/^https:\/\/([^/?#]+)/i.exec(raw)?.[1].toLowerCase();
  if(!authority||!hosts.has(authority))continue;
  let u:URL;try{u=new URL(raw);}catch{continue;}
  if(u.protocol!=='https:'||u.username||u.password||u.port||u.hostname!==authority)continue;
  let id:string|null=null;
  if(authority==='youtu.be')id=/^\/([A-Za-z0-9_-]{11})$/.exec(u.pathname)?.[1]??null;
  else if(u.pathname==='/watch'&&u.searchParams.getAll('v').length===1)id=u.searchParams.get('v');
  else id=/^\/(?:shorts|live|embed)\/([A-Za-z0-9_-]{11})$/.exec(u.pathname)?.[1]??null;
  if(id&&validYoutubeId(id))return id;
 }
 return null;
}
export const youtubeEmbedUrl=(id:string)=>validYoutubeId(id)?'https://www.youtube-nocookie.com/embed/'+id+'?autoplay=0&playsinline=1':null;
export const youtubeWatchUrl=(id:string)=>validYoutubeId(id)?'https://www.youtube.com/watch?v='+id:null;
