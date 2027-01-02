<script lang="ts">
 import { enhance } from '$app/forms';
 let {data,form} = $props();
 let show = $state(false);
 let busy = $state(false);
</script>
<svelte:head>
 <title>FAMEDIA | Forum Alumni Al Muttaqin Jepara</title>
 <meta name="description" content="FAMEDIA, jejaring sosial Forum Alumni Al Muttaqin Jepara. Jalin silaturahmi, temukan teman alumni dan peluang usaha."/>
 <meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/>
</svelte:head>
<main class="login-page">
 <section class="intro"><img src="/img/fam.png" alt="FAM" width="144" height="144"/><span class="eyebrow">FORUM ALUMNI AL MUTTAQIN</span><h1>Satu almamater.<br/>Sejuta cerita.</h1><p>Jalin silaturahmi dan tumbuhkan jaringan usaha bersama alumni.</p><a href="https://famedia.web.id/tentang/">Tentang FAMEDIA</a></section>
 <section class="login-card">
 <img class="mobile-logo" src="/img/fam.png" alt="FAM" width="84" height="84"/>
 <p class="preview-label">Pratinjau lokal · akun uji saja</p>
 <h2>Masuk ke FAM FAALUJA</h2>
 <p class="muted">Terhubung kembali dengan keluarga Alumni Almuttaqin.</p>
 {#if data.linked}<p class="notice">Tautan postingan belum didukung oleh pratinjau ini. Gunakan aplikasi yang sekarang.</p>{/if}
 <form method="POST" use:enhance={() => { busy=true; return async ({update}) => { try {await update();} finally {busy=false;} };}}>
  <label for="email">Email</label><input id="email" name="email" type="email" required autocomplete="off" placeholder="Email pengujian" maxlength="254" disabled={!data.enabled}/>
  <label for="password">Kata sandi</label><div class="password-wrap"><input id="password" name="password" type={show?'text':'password'} required autocomplete="off" placeholder="Kata sandi pengujian" maxlength="256" disabled={!data.enabled}/><button type="button" class="eye" onclick={()=>show=!show}>{show?'Sembunyikan':'Lihat'}</button></div>
  {#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}
  <button class="primary" name="operation" value="login" type="submit" disabled={busy||!data.enabled}>{busy?'Memproses…':'Masuk (uji)'}</button>
  <button class="secondary" type="submit" name="operation" value="signup" disabled={busy||!data.enabled}>Buat akun baru (uji)</button>
  <button class="secondary" type="submit" name="operation" value="resend" formnovalidate disabled={busy||!data.enabled}>Kirim ulang link aktivasi</button>
  <button class="secondary" type="submit" name="operation" value="recover" formnovalidate disabled={busy||!data.enabled}>Buat / Lupa kata sandi</button>
 </form>
 <a class="secondary" href="https://famedia.web.id/?app=web">Buka FAMEDIA resmi</a>
 <p class="muted small">Pendaftaran dan permintaan tautan hanya simulasi lokal. Jangan gunakan akun asli di pratinjau.</p>
 <footer><a href="https://famedia.web.id/tentang/">Tentang</a><a href="https://famedia.web.id/privasi/">Privasi</a><a href="https://famedia.web.id/ketentuan/">Ketentuan</a><a href="https://famedia.web.id/hapus-akun/">Hapus akun</a></footer>
 </section>
</main>
