<script lang="ts">
 import {likelyCard} from '#lib/linked-text.ts';
 import {onDestroy} from 'svelte';
 let {id,body,isPublic,photo,repost=false,disabled=false}:{id:string;body:string;isPublic:boolean;photo:boolean;repost?:boolean;disabled?:boolean}=$props();
 type Card={url:string;host:string;title:string;image:string|null};
 let key=$derived(id+'|'+body+'|'+isPublic+'|'+photo+'|'+repost+'|'+disabled);
 let card=$state<Card|null>(null),busy=$state(false),unavailable=$state(false),cardKey=$state('');
 let pending:AbortController|undefined;
 onDestroy(()=>pending?.abort());
 async function show(){
  if(busy||disabled||!isPublic||photo||repost)return;
  pending?.abort();const controller=new AbortController();pending=controller;
  const requestedKey=key;busy=true;card=null;unavailable=false;
  try{
   const r=await fetch('/api/link-preview/'+encodeURIComponent(id),{signal:controller.signal,cache:'no-store',credentials:'same-origin'});
   const data=await r.json();
   if(controller.signal.aborted||key!==requestedKey)return;
   cardKey=key;
   if(!r.ok||typeof data.title!=='string'||typeof data.url!=='string'||typeof data.host!=='string'){unavailable=true;return;}
   card=data;
  }catch{if(!controller.signal.aborted&&key===requestedKey){cardKey=key;unavailable=true;}}
  finally{if(pending===controller){pending=undefined;busy=false;}}
 }
</script>
{#if isPublic&&!photo&&!repost&&!body.startsWith('[UMKM FAM]')&&likelyCard(body)&&!disabled}
 {#if card&&cardKey===key}
 <a class="link-card" href={card.url} target="_blank" rel="noopener noreferrer">
 {#if card.image}<img src={card.image} alt="" loading="lazy" onerror={e=>e.currentTarget.hidden=true}/>{/if}
 <div class="link-card-text"><small>{card.host}</small><strong>{card.title}</strong></div></a>
 {:else if unavailable&&cardKey===key}<p class="small muted">Pratinjau belum tersedia. Tautan tetap dapat dibuka.</p>
 {:else}<button class="secondary compact" type="button" onclick={show} disabled={busy}>{busy?'Memuat pratinjau…':'Tampilkan pratinjau tautan'}</button>{/if}
{/if}
<style>.link-card{display:block;border:1px solid #ccdcd2;border-radius:10px;overflow:hidden;text-decoration:none;color:inherit;max-width:100%;margin:8px 0}.link-card img{display:block;width:100%;max-height:260px;object-fit:contain;background:#f3f6f4}.link-card img[hidden]{display:none}.link-card-text{display:flex;flex-direction:column;padding:10px;gap:5px;overflow-wrap:anywhere}.link-card small{color:#60736a}</style>
