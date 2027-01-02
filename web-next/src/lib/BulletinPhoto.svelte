<script lang="ts">
 import type {Kind} from '#lib/bulletin.ts';
 let {kind,id,version,manual=false}:{kind:Kind;id:string;version:string;manual?:boolean}=$props();
 let requested=$state(false),failed=$state(false);
 let src=$derived('/media/bulletin/'+kind+'/'+id+'/'+version);
</script>
{#if (!manual||requested)&&!failed}
<a href={src} target="_blank" rel="noreferrer" aria-label="Lihat foto ukuran penuh"><img class="post-photo" src={src} alt="Foto pengumuman atau agenda" loading="lazy" decoding="async" onerror={()=>failed=true}/></a>
{:else}
<p class="small muted">{failed?'Foto belum dapat dimuat.':'Foto tersedia; muat jika diperlukan.'}</p><button type="button" class="secondary compact" onclick={()=>{requested=true;failed=false;}}>Muat foto</button>
{/if}
