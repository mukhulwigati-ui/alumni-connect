<script lang="ts">
 let {kind,ids,quota,onCounts}:{kind:'post'|'comment';ids:string[];quota:number;onCounts:(counts:Record<string,number>)=>void}=$props();
 $effect(()=>{
  const eligible=new Set(ids);
  onCounts({});
  if(quota>=2||typeof IntersectionObserver==='undefined'||!eligible.size||eligible.size>31)return;
  const seen=new Set<string>(),pending=new Set<string>(),timers=new Map<string,ReturnType<typeof setTimeout>>(),counts:Record<string,number>={};
  let flushTimer:ReturnType<typeof setTimeout>|undefined,disposed=false,flushing=false;
  const controller=new AbortController();
  const schedule=()=>{if(!disposed&&!document.hidden&&!flushTimer&&!flushing&&pending.size)flushTimer=setTimeout(flush,5000);};
  async function flush(){
   flushTimer=undefined;
   if(disposed||document.hidden||!pending.size||flushing)return;
   const batch=[...pending].slice(0,20);for(const id of batch)pending.delete(id);
   flushing=true;
   try{
    const res=await fetch(kind==='post'?'/api/views':'/api/comment-views',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({ids:batch}),signal:controller.signal});
    if(!res.ok||disposed)return;
    const result=await res.json();
    if(!disposed&&Array.isArray(result.rows)){for(const r of result.rows)if(batch.includes(r.id)&&Number.isSafeInteger(r.views)&&r.views>=0)counts[r.id]=r.views;onCounts({...counts});}
   }catch{/* Optional metric; no automatic retries. */}
   finally{flushing=false;schedule();}
  }
  const attr='data-impression-'+kind;
  const observer=new IntersectionObserver(entries=>{
   for(const entry of entries){
    const id=entry.target.getAttribute(attr);
    if(!id||!eligible.has(id)||seen.has(id))continue;
    if(!entry.isIntersecting||entry.intersectionRatio<0.35||document.hidden){clearTimeout(timers.get(id));timers.delete(id);continue;}
    if(timers.has(id))continue;
    timers.set(id,setTimeout(()=>{
     timers.delete(id);if(disposed||document.hidden||seen.has(id))return;
     seen.add(id);pending.add(id);schedule();
    },1000));
   }
  },{threshold:[0,0.35]});
  const cards=[...document.querySelectorAll<HTMLElement>('['+attr+']')].filter(n=>eligible.has(n.getAttribute(attr)||''));
  for(const n of cards)observer.observe(n);
  function visibility(){
   if(document.hidden){for(const t of timers.values())clearTimeout(t);timers.clear();clearTimeout(flushTimer);flushTimer=undefined;for(const id of pending)seen.delete(id);pending.clear();}
   else{for(const n of cards){observer.unobserve(n);observer.observe(n);}}
  }
  document.addEventListener('visibilitychange',visibility);
  return ()=>{disposed=true;controller.abort();observer.disconnect();clearTimeout(flushTimer);for(const t of timers.values())clearTimeout(t);document.removeEventListener('visibilitychange',visibility);};
 });
</script>
