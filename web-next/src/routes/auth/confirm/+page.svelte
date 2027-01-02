<script lang="ts">
 import {onMount} from 'svelte';
 import {enhance} from '$app/forms';
 let {data,form}=$props();
 let token=$state('');
 let invalid=$state(false);
 onMount(()=>{
  const p=new URLSearchParams(location.hash.slice(1)),v=p.get('token_hash')||'';
  if(p.getAll('token_hash').length===1&&p.getAll('type').length===1&&p.get('type')==='signup'&&/^[A-Za-z0-9_-]{32,256}$/.test(v))token=v;else invalid=true;
  history.replaceState(history.state,'',location.pathname);
  const clear=()=>{token='';};
  addEventListener('pagehide',clear);
  return ()=>removeEventListener('pagehide',clear);
 });
</script>
<svelte:head><title>Konfirmasi akun uji | FAMEDIA</title></svelte:head>
<main class="login-page"><section class="login-card"><h1>Konfirmasi email (uji)</h1><p>Simulasi lokal. Konfirmasi hanya setelah Anda menekan tombol.</p>
{#if data.signedIn}<p class="notice">Keluar dahulu dari akun saat ini sebelum membuka tautan lagi.</p><form action="/logout" method="POST"><button class="secondary">Keluar</button></form>
{:else if token&&data.enabled}<form method="POST" use:enhance={()=>async({result,update})=>{if(result.type==='redirect'&&result.location==='/feed'){token='';location.replace('/feed');}else await update();}}><input name="token" type="hidden" value={token}/><input name="type" type="hidden" value="signup"/><button class="primary">Konfirmasi email</button></form>
{:else if invalid}<p class="notice">Tautan tidak valid atau kedaluwarsa. Minta tautan baru.</p>{/if}
{#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}<a href="/">Kembali ke masuk</a></section></main>
