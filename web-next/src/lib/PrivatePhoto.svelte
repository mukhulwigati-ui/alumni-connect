<script lang="ts">
 let { id, manual = false, kind="post" }: { id: string; manual?: boolean; kind?:"post"|"comment" } = $props();
 let src=$derived("/media/"+(kind==="comment"?"comment":"photo")+"/"+id);
 let requested = $state(false);
 let failed = $state(false);
</script>
{#if (!manual || requested) && !failed}
 <a href={src} target="_blank" rel="noreferrer" aria-label="Lihat foto ukuran penuh"><img class="post-photo" src={src} alt={kind==="comment"?"Foto komentar":"Foto postingan uji"} loading="lazy" decoding="async" onerror={()=>failed=true}/></a>
{:else}
 <p class="muted small">{failed?'Foto belum dapat dimuat.':'Foto tersedia. Pembacaan dibatasi sementara untuk menjaga kuota.'}</p>
 <button class="secondary compact" type="button" onclick={()=>{requested=true;failed=false;}}>Muat foto</button>
{/if}
