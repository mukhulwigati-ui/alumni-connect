<script lang="ts">
 import {enhance} from '$app/forms';
 import {preparePhotoForm} from '#lib/client/photo-form.ts';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {data,form} = $props();
 let photoError=$state('');
</script>
<svelte:head><title>Beranda uji | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><form method="POST" action="/logout"><button class="secondary compact">Keluar</button></form></header>
<main class="feed-shell">
 <aside><h2>FAMEDIA</h2><p class="muted">Pratinjau beranda · data sintetis</p><a class="nav-link" href="/feed">Beranda</a><p class="small muted">Fitur lain masih menggunakan versi resmi.</p><a href="https://famedia.web.id/?app=web">Buka aplikasi resmi ↗</a></aside>
 <section class="timeline"><h1>Beranda</h1>
 {#if data.state==='approved'}
 <p class="muted">Selamat datang, {data.name}.</p><nav class="profile-tabs"><a href="/directory">Teman Alumni</a><a href={"/profile/"+data.viewerId}>Profil Saya</a><a href="/saved">Tersimpan</a><a href="/inbox">Inbox</a><a href="/bulletin/announcement">Pengumuman</a><a href="/bulletin/agenda">Agenda Alumni</a></nav>
 <nav class="profile-tabs feed-sort"><a href="/feed?mode=ranked" aria-current={data.mode==='ranked'&&!data.term?'page':undefined}>Untuk Anda</a><a href="/feed" aria-current={data.mode==='latest'&&!data.term?'page':undefined}>Terbaru</a></nav>
 <form method="GET" action="/feed" class="feed-search"><label for="post-search" class="small">Cari postingan atau #tagar</label><div><input id="post-search" name="q" maxlength="100" value={data.term} placeholder="Cari di FAMEDIA"/><button class="secondary compact" type="submit">Cari</button></div></form>
 {#if data.term}<p class="muted">Hasil untuk “{data.term}” · <a href="/feed">Hapus pencarian</a></p>{:else if data.rankingFailed}<p class="notice">Peringkat belum tersedia. Menampilkan postingan terbaru.</p>{/if}
 {#if data.quotaMode<3&&!data.term}
 <form class="composer" method="POST" enctype="multipart/form-data" action="?/publish" use:enhance={preparePhotoForm(text=>photoError=text)}>
  <label for="post-text">Buat postingan</label>
  <textarea id="post-text" name="body" placeholder="Apa kabar, Alumni?" maxlength="2000" rows="3" value={form?.draft?.body??''}></textarea>
  <input type="hidden" name="operation" value={form?.draft?.operation??data.operation}/>
  <label>Foto (opsional)<input type="file" name="photo" accept="image/jpeg,image/png,image/webp"/></label>{#if photoError}<p class="notice" role="alert">{photoError}</p>{/if}
  <label for="audience">Audiens</label><select id="audience" name="audience" value={form?.draft?.isPublic?'public':'private'}><option value="private">Khusus FAM</option><option value="public">Publik</option></select>
  <label class="check-label"><input type="checkbox" name="publicConsent" value="yes"/> Jika memilih Publik, saya memahami siapa pun dapat melihat isi postingan dan mesin pencari dapat menyimpannya.</label>
  {#if form&&'needsTerms' in form&&form.needsTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
  {#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}{#if form&&"existingId" in form&&form.existingId}<a href={"/post/"+form.existingId}>Buka postingan yang tersimpan</a>{/if}
  <button class="primary compact" type="submit">Posting (uji)</button>
 </form>
 {:else if data.quotaMode>=3}<p class="notice">Pengiriman dibatasi sementara untuk menjaga kuota.</p>{/if}
 {#each data.posts as post (post.id)}
 <article class="post" data-post-id={post.id}><div class="post-head"><span class="avatar" aria-hidden="true">{post.author?.slice(0,1)||'A'}</span><div><a href={"/profile/"+post.authorId}><strong>{post.author}</strong></a><time datetime={post.created_at}>{new Date(post.created_at).toISOString().slice(0,10)}</time></div></div><p class="post-body">{post.body}</p>{#if post.photo_attached}<PrivatePhoto id={post.id} manual={data.mediaMode>=4}/>{/if}<p class="small muted">{post.is_public?"Publik (uji)":"Khusus FAM"}</p><a class="post-action" href={"/post/"+post.id}>Komentar dan balasan</a> <a class="post-action" href={"/post/"+post.id+"#post-options"}>Opsi</a></article>
 {:else}<p>{data.term?"Tidak ditemukan postingan yang cocok.":"Belum ada postingan."}</p>{/each}
 {#if data.more}<a class="secondary page-links" href={data.more}>Muat postingan lebih lama</a>{/if}
 {:else if data.state==='pending'}<p class="notice">Keanggotaan belum terverifikasi. Beranda tidak dapat diakses.</p>
 {:else if data.state==='maintenance'}<p class="notice">Komunitas sementara dibatasi untuk menjaga kuota.</p>
 {:else}<p class="notice" role="alert">Beranda belum dapat dimuat. Silakan coba lagi.</p>{/if}
 </section>
 <aside class="right"><h2>FAM FAALUJA</h2><p class="muted">Silaturahmi · Jaringan bisnis · Kerjasama</p></aside>
</main>
