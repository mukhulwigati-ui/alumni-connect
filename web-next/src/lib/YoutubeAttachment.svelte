<script lang="ts">
 import {onMount} from 'svelte';
 import {youtubeVideoId,youtubeEmbedUrl,youtubeWatchUrl} from '#lib/youtube.ts';
 let {body}:{body:string}=$props();
 let videoId=$derived(youtubeVideoId(body));
 let active=$state<string|null>(null),host=$state<HTMLElement>();
 const instance={};
 const playEvent='fam-youtube-open';
 function play(){
  if(!videoId)return;
  // Only an explicit click creates an iframe. Stop the previously opened player.
  window.dispatchEvent(new CustomEvent(playEvent,{detail:instance}));
  active=videoId;
 }
 onMount(()=>{
  if(!videoId)return;
  function other(e:Event){if((e as CustomEvent).detail!==instance)active=null;}
  window.addEventListener(playEvent,other);
  const observer=typeof IntersectionObserver==='undefined'?null:new IntersectionObserver(entries=>{
   if(entries.some(e=>!e.isIntersecting))active=null;
  });
  if(host)observer?.observe(host);
  return ()=>{window.removeEventListener(playEvent,other);observer?.disconnect();};
 });
</script>
{#if videoId}
 <section class="video-attachment" bind:this={host} aria-label="Video YouTube">
 {#if active===videoId}
  <iframe title="Video YouTube" src={youtubeEmbedUrl(videoId)??undefined} allow="encrypted-media; picture-in-picture; fullscreen" sandbox="allow-scripts allow-same-origin allow-presentation" referrerpolicy="strict-origin" allowfullscreen></iframe>
  <button class="secondary compact" type="button" onclick={()=>active=null}>Tutup video</button>
 {:else}
  <button class="video-play" type="button" onclick={play}><span aria-hidden="true">▶</span> Tampilkan video YouTube</button>
  <p class="small muted">Pemutar dimuat hanya ketika dipilih. Video berasal dari YouTube dan dapat menggunakan kuota internet.</p>
 {/if}
 <a class="small" href={youtubeWatchUrl(videoId)??undefined} target="_blank" rel="noopener noreferrer">Buka di YouTube</a>
 </section>
{/if}
<style>
 .video-attachment{margin:12px 0;padding:10px;border:1px solid #ccdcd2;border-radius:10px}
 .video-play{display:flex;width:100%;aspect-ratio:16/9;align-items:center;justify-content:center;gap:10px;background:#f7faf8;color:#172d21;border:1px solid #dce8de;border-radius:8px;font:inherit;font-weight:700;cursor:pointer}
 .video-play span{background:#b91c1c;color:white;padding:9px 16px;border-radius:10px}
 iframe{width:100%;aspect-ratio:16/9;border:0;border-radius:8px}
</style>
