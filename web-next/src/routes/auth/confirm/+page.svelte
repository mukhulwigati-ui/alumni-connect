<script lang="ts">
 import {onMount} from 'svelte';
 import {enhance} from '$app/forms';
 let {data,form}=$props();
 let token=$state('');
 let type=$state('');
 let flowId=$state('');
 let busy=$state(false);
 let password=$state(''),confirmation=$state('');
 let invalid=$state(false);
 onMount(()=>{
  const p=new URLSearchParams(location.hash.slice(1)),v=p.get('token_hash')||'',q=new URLSearchParams(location.search),code=q.get('code')||'',purpose=q.get('purpose'),flow=q.get('sb_flow_id')||'';
  if(!location.hash&&q.size===3&&q.getAll('code').length===1&&q.getAll('purpose').length===1&&q.getAll('sb_flow_id').length===1&&['signup','recovery'].includes(purpose||'')&&/^[A-Za-z0-9_-]{16,256}$/.test(code)&&/^[A-Za-z0-9_-]{8,64}$/.test(flow)){token=code;type='pkce-'+purpose;flowId=flow;}
  else if(!location.search&&p.getAll('token_hash').length===1&&p.getAll('type').length===1&&['signup','invite','recovery'].includes(p.get('type')||'')&&/^[A-Za-z0-9_-]{32,256}$/.test(v)){token=v;type=p.get('type')||'';}else invalid=true;
  history.replaceState(history.state,'',location.pathname);
  const clear=()=>{token='';password='';confirmation='';};
  addEventListener('pagehide',clear);
  return ()=>removeEventListener('pagehide',clear);
 });
</script>
<svelte:head><title>Konfirmasi akun uji | FAMEDIA</title></svelte:head>
<main class="login-page"><section class="login-card"><h1>{type==='invite'?'Aktifkan akun (uji)':(type==='recovery'||type==='pkce-recovery')?'Atur ulang kata sandi (uji)':'Konfirmasi email (uji)'}</h1><p>Simulasi lokal. Konfirmasi hanya setelah Anda menekan tombol.</p>
{#if data.signedIn}<p class="notice">Keluar dahulu dari akun saat ini sebelum membuka tautan lagi.</p><a href="/feed" data-sveltekit-reload class="secondary">Buka beranda untuk keluar</a>
{:else if token&&data.enabled}<form method="POST" use:enhance={({cancel})=>{if(busy){cancel();return;}busy=true;return async({result,update})=>{try{if(result.type==='redirect'&&['/feed','/auth/done','/auth/confirmed'].includes(result.location)){token='';password='';confirmation='';location.replace(result.location);}else {password='';confirmation='';await update();}}finally{busy=false;}};}}><input name="token" type="hidden" value={token}/><input name="type" type="hidden" value={type}/>{#if flowId}<input name="flowId" type="hidden" value={flowId}/>{/if}
{#if type==='invite'||type==='recovery'||type==='pkce-recovery'}
<label>Kata sandi baru<input name="password" type="password" autocomplete="new-password" minlength="10" maxlength="256" required bind:value={password}/></label>
<label>Ulangi kata sandi<input name="confirmation" type="password" autocomplete="new-password" minlength="10" maxlength="256" required bind:value={confirmation}/></label>
{/if}<button class="primary" disabled={busy}>{(type==='signup'||type==='pkce-signup')?'Konfirmasi email':'Simpan kata sandi'}</button></form>
{:else if invalid}<p class="notice">Tautan tidak valid atau kedaluwarsa. Minta tautan baru.</p>{/if}
{#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}<a href="/" data-sveltekit-reload>Kembali ke masuk</a></section></main>
