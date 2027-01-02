<script lang="ts">
 let { id, manual = false }: { id: string; manual?: boolean } = $props();
 let requested = $state(false);
 let failed = $state(false);
</script>
{#if (!manual || requested) && !failed}
 <img class="post-photo" src={'/media/photo/'+id} alt="Foto postingan uji" loading="lazy" decoding="async" onerror={()=>failed=true}/>
{:else}
 <p class="muted small">{failed?'Foto belum dapat dimuat.':'Foto tersedia. Pembacaan dibatasi sementara untuk menjaga kuota.'}</p>
 <button class="secondary compact" type="button" onclick={()=>{requested=true;failed=false;}}>Muat foto</button>
{/if}
