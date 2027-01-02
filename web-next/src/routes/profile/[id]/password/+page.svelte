<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 let {data,form}=$props();
</script>
<svelte:head><title>Ubah kata sandi — FAMEDIA (uji)</title></svelte:head>
<main class="page-main">
 <header class="topbar"><a href={'/profile/'+data.profileId}>← Profil</a><strong>Pengaturan akun</strong></header>
 <section class="card password-panel">
  <h1>Ubah kata sandi</h1>
  <p>Gunakan minimal 10 karakter dan kombinasi yang sulit ditebak. Untuk keamanan, masukkan kata sandi saat ini.</p>
  {#if form?.message}<p class="notice" role={form.success?'status':'alert'}>{form.message}</p>{/if}
  <form method="POST">
   <label>Kata sandi saat ini<input type="password" name="current" required autocomplete="current-password" maxlength="512"/></label>
   <label>Kata sandi baru<input type="password" name="password" required autocomplete="new-password" minlength="10" maxlength="128"/></label>
   <label>Ulangi kata sandi baru<input type="password" name="confirmation" required autocomplete="new-password" minlength="10" maxlength="128"/></label>
   <button class="primary">Simpan kata sandi (uji)</button>
  </form>
  <p class="small muted">Lupa kata sandi? Keluar dari akun, lalu gunakan menu pemulihan dengan email pada halaman masuk.</p>
 </section>
</main>
<MobileNav profile={data.profileId}/>
<style>.password-panel{max-width:480px;margin:20px auto;padding:16px}.password-panel label{display:grid;gap:6px;margin-bottom:12px}.password-panel input{padding:10px;border:1px solid #dce8de;border-radius:8px;width:100%;box-sizing:border-box}</style>
