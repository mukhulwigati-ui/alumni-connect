const metricLabels:Record<string,string>={database_bytes:'Database Supabase',storage_bytes:'Storage Supabase',supabase_uncached_egress:'Transfer Supabase tanpa cache',supabase_cached_egress:'Transfer Supabase dari cache',r2_storage_bytes:'Kapasitas R2',r2_class_a:'Operasi R2 Kelas A',r2_class_b:'Operasi R2 Kelas B',worker_requests:'Permintaan Cloudflare Workers',github_actions_minutes:'Menit GitHub Actions',github_actions_cache_bytes:'Cache GitHub Actions',github_actions_artifact_bytes:'Artefak GitHub Actions',fcm_messages:'Pesan Firebase',supabase_mau:'Pengguna aktif bulanan'};
const number=(v:unknown)=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=0?v:null;
const mode=(v:unknown)=>number(v)!==null&&Number(v)<=4?Number(v):null;
const date=(v:unknown)=>typeof v==='string'&&Number.isFinite(Date.parse(v))?new Date(v).toISOString():null;
const object=(v:unknown):Record<string,unknown>=>v&&typeof v==='object'&&!Array.isArray(v)?v as Record<string,unknown>:{};
export const modeLabel=(n:number|null)=>n===null?'Belum diketahui':['Normal','Hemat','Hemat maksimum','Pembatasan','Pemeliharaan'][n]||'Belum diketahui';
export function forecast(item:{id:string;cadence:unknown;stale:boolean;used:number|null;limit:number|null;checked:string|null;reset:string|null},now=Date.now()){
 const daily=item.id==='worker_requests'&&item.cadence==='day',monthly=['r2_class_a','r2_class_b'].includes(item.id)&&item.cadence==='month';
 if(!daily&&!monthly||item.stale||item.used===null||item.limit===null||item.limit<=0||!item.checked||!item.reset)return null;
 const reset=new Date(item.reset),observed=Date.parse(item.checked),end=reset.getTime();
 if(now>=end||observed>now||reset.getUTCHours()||reset.getUTCMinutes()||reset.getUTCSeconds()||reset.getUTCMilliseconds()||monthly&&reset.getUTCDate()!==1)return null;
 const start=daily?end-86400000:Date.UTC(reset.getUTCFullYear(),reset.getUTCMonth()-1,1),elapsed=observed-start;
 if(elapsed<(daily?3600000:2*86400000)||elapsed>=end-start)return null;
 const projected=item.used*(end-start)/elapsed;
 return Number.isFinite(projected)?{projected:Math.ceil(projected),exceeds:projected>=item.limit}:null;
}
export function projectQuota(raw:unknown){
 const source=object(raw),override=object(source.media_override),app=object(source.app_egress),cleanup=object(source.cleanup_health);
 if(!Array.isArray(source.metrics)||source.metrics.length>40)return null;
 const metrics=source.metrics.flatMap(value=>{
  const m=object(value),id=String(m.id||'');if(!Object.hasOwn(metricLabels,id))return [];
  const row={id,label:metricLabels[id],used:number(m.used),limit:number(m.limit),estimate:number(m.estimated_upper),checked:date(m.checked_at),reset:date(m.reset_at),cadence:['day','month','capacity','minute'].includes(String(m.cadence))?String(m.cadence):null,stale:m.stale!==false,mode:mode(m.mode),source:['provider','database','estimate'].includes(String(m.source))?String(m.source):null,bytes:id.endsWith('_bytes')||id.endsWith('egress')};
  return [{...row,forecast:forecast(row)}];
 });
 return {mode:mode(source.mode),read:mode(source.media_read_mode),write:mode(source.media_write_mode),manual:mode(source.manual_mode),override:{mode:mode(override.mode),expires:date(override.expires_at)},metrics,app:{reports:number(app.reports),last:date(app.last_observed),cached:number(app.cached_bytes),uncached:number(app.uncached_bytes),unknown:number(app.unclassified_bytes)},cleanup:{mode:['off','dry-run','live'].includes(String(cleanup.mode))?String(cleanup.mode):null,candidates:number(cleanup.candidates),queued:number(cleanup.queued),verified:date(cleanup.verified_preview_at),last:date(cleanup.last_batch_at)}};
}
