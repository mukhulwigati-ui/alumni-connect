<script lang="ts">
 let {id,kind,label,large=false,available}:{id:string;kind:'avatar'|'banner';label:string;large?:boolean;available?:boolean}=$props();
 let failed=$state(false);
 let src=$derived('/media/profile/'+id+'/'+kind);
 $effect(()=>{id;kind;failed=false;});
</script>
{#if !failed&&available!==false}
 <a class={['member-image',kind,large&&'large']} href={src} target="_blank" rel="noreferrer" aria-label={'Lihat foto '+(kind==='avatar'?'profil':'banner')+' '+label}>
  <img src={src} alt={kind==='avatar'?'Foto profil '+label:'Banner '+label} loading="lazy" decoding="async" onerror={()=>failed=true}/>
 </a>
{:else if kind==='avatar'}
 <span class={['member-image','avatar-fallback',large&&'large']} aria-label={label}>{label.slice(0,1).toUpperCase()}</span>
{:else}
 <div class="banner-fallback"></div>
{/if}
