<script lang="ts">
 import LinkedText from '#lib/LinkedText.svelte';
 import LinkCard from '#lib/LinkCard.svelte';
 import MentionEditor from '#lib/MentionEditor.svelte';
 import {enhance} from '$app/forms';
 import {notificationLabel} from '#lib/notifications.ts';
 import {preparePhotoForm} from '#lib/client/photo-form.ts';
 import PollCard from '#lib/PollCard.svelte';
 import OriginalCard from '#lib/OriginalCard.svelte';
 import {parsePromotion,promotionPrefix} from '#lib/promotion.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {data,form} = $props();
 let impressionCounts=$state<Record<string,number>>({});
 $effect(()=>{
  impressionCounts={};
  if(data.state!=='approved'||data.quotaMode>=2||typeof IntersectionObserver==='undefined')return;
  const viewer=data.viewerId, ids=new Set(data.posts.filter(p=>p.authorId!==viewer).map(p=>p.id));
  const seen=new Set<string>(),pending=new Set<string>(),timers=new Map<string,ReturnType<typeof setTimeout>>();
  let flushTimer:ReturnType<typeof setTimeout>|undefined, disposed=false;
  const controller=new AbortController();
  const flush=async()=>{
   flushTimer=undefined;
   if(disposed||document.hidden||!pending.size)return;
   const batch=[...pending].slice(0,20);pending.clear();
   try{
    const res=await fetch('/api/views',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({ids:batch}),signal:controller.signal});
    if(!res.ok||disposed)return;
    const result=await res.json();
    if(!disposed&&Array.isArray(result.rows)){const next:Record<string,number>={};for(const r of result.rows)if(batch.includes(r.id)&&Number.isSafeInteger(r.views)&&r.views>=0)next[r.id]=r.views;impressionCounts={...impressionCounts,...next};}
   }catch{/* Optional metric: never interrupt browsing or automatically retry. */}
  };
  const observer=new IntersectionObserver(entries=>{
   for(const entry of entries){
    const id=(entry.target as HTMLElement).dataset.postId;
    if(!id||!ids.has(id)||seen.has(id))continue;
    if(!entry.isIntersecting||entry.intersectionRatio<0.35||document.hidden){clearTimeout(timers.get(id));timers.delete(id);continue;}
    if(timers.has(id))continue;
    timers.set(id,setTimeout(()=>{
     timers.delete(id);if(disposed||document.hidden||seen.has(id))return;
     seen.add(id);pending.add(id);if(!flushTimer)flushTimer=setTimeout(flush,5000);
    },1000));
   }
  },{threshold:[0,0.35]});
  const cards=[...document.querySelectorAll<HTMLElement>('article[data-post-id]')].filter(n=>ids.has(n.dataset.postId||''));
  for(const n of cards)observer.observe(n);
  function visibility(){if(document.hidden){for(const t of timers.values())clearTimeout(t);timers.clear();clearTimeout(flushTimer);flushTimer=undefined;pending.clear();}else{for(const n of cards){observer.unobserve(n);observer.observe(n);}}}
  document.addEventListener('visibilitychange',visibility);
  return ()=>{disposed=true;controller.abort();observer.disconnect();clearTimeout(flushTimer);for(const t of timers.values())clearTimeout(t);document.removeEventListener('visibilitychange',visibility);};
 });
 let photoError=$state('');
 import {page} from '$app/state';
 let actionQuery=$derived.by(()=>{const q=new URLSearchParams();for(const key of ['mode','q','before','key']){const value=page.url.searchParams.get(key);if(value)q.set(key,value);}return q.size?'&'+q.toString():'';});
 let voteAction=$derived('?/vote'+actionQuery);
 let reactionAction=$derived('?/react'+actionQuery);
</script>
<svelte:head><title>Beranda uji | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><form method="POST" action="/logout"><button class="secondary compact">Keluar</button></form></header>
<main class="feed-shell">
 <aside><h2>FAMEDIA</h2><p class="muted">Pratinjau beranda · data sintetis</p><a class="nav-link" href="/feed">Beranda</a><p class="small muted">Fitur lain masih menggunakan versi resmi.</p><a href="https://famedia.web.id/?app=web">Buka aplikasi resmi ↗</a></aside>
 <section class="timeline"><h1>Beranda</h1>
 {#if data.state==='approved'}
 <p class="muted">Selamat datang, {data.name}.</p><nav class="profile-tabs"><a href="/directory">Teman Alumni</a><a href="/konsul">Konsul</a><a href="/umkm">UMKM</a><a href={"/profile/"+data.viewerId}>Profil Saya</a><a href="/saved">Tersimpan</a><a href="/inbox">Inbox</a><a href="/notifications">Notifikasi{#if data.notificationCount&&data.notificationCount>0} <span class="badge">({notificationLabel(data.notificationCount)})</span>{/if}</a><a href="/bulletin/announcement">Pengumuman</a><a href="/bulletin/agenda">Agenda Alumni</a></nav>
 <nav class="profile-tabs feed-sort"><a href="/feed?mode=ranked" aria-current={data.mode==='ranked'&&!data.term?'page':undefined}>Untuk Anda</a><a href="/feed" aria-current={data.mode==='latest'&&!data.term?'page':undefined}>Terbaru</a></nav>
 <form method="GET" action="/feed" class="feed-search"><label for="post-search" class="small">Cari postingan atau #tagar</label><div><input id="post-search" name="q" maxlength="100" value={data.term} placeholder="Cari di FAMEDIA"/><button class="secondary compact" type="submit">Cari</button></div></form>
 {#if data.term}<p class="muted">Hasil untuk “{data.term}” · <a href="/feed">Hapus pencarian</a></p>{:else if data.rankingFailed}<p class="notice">Peringkat belum tersedia. Menampilkan postingan terbaru.</p>{/if}
 {#if data.quotaMode<3&&!data.term}
 <form class="composer" method="POST" enctype="multipart/form-data" action="?/publish" use:enhance={preparePhotoForm(text=>photoError=text)}>
  <MentionEditor id="post-text" label="Buat postingan" placeholder="Apa kabar, Alumni?" maxlength={2000} rows={3} value={form?.draft?.body??''}/>
  <input type="hidden" name="operation" value={form?.draft?.operation??data.operation}/>
  <label>Foto (opsional)<input type="file" name="photo" accept="image/jpeg,image/png,image/webp"/></label>{#if photoError}<p class="notice" role="alert">{photoError}</p>{/if}
  <details open={Boolean(form?.draft?.pollOptions?.some(x=>x))}><summary>Buat polling (opsional)</summary><p class="small muted">Tuliskan pertanyaan pada isi postingan, minimal dua pilihan.</p>{#each [1,2,3,4] as n}<label>Pilihan {n}<input name={'option'+n} maxlength="60" value={form?.draft?.pollOptions?.[n-1]??''}/></label>{/each}<label>Durasi<select name="pollHours" value={form?.draft?.pollHours??'24'}><option value="1">1 jam</option><option value="24">1 hari</option><option value="72">3 hari</option><option value="168">7 hari</option></select></label></details>
  <label for="audience">Audiens</label><select id="audience" name="audience" value={form?.draft?.isPublic?'public':'private'}><option value="private">Khusus FAM</option><option value="public">Publik</option></select>
  <label class="check-label"><input type="checkbox" name="publicConsent" value="yes"/> Jika memilih Publik, saya memahami siapa pun dapat melihat isi postingan dan mesin pencari dapat menyimpannya.</label>
  {#if form&&'needsTerms' in form&&form.needsTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
  {#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}{#if form&&"existingId" in form&&form.existingId}<a href={"/app/post/"+form.existingId}>Buka postingan yang tersimpan</a>{/if}
  <button class="primary compact" type="submit">Posting (uji)</button>
 </form>
 {:else if data.quotaMode>=3}<p class="notice">Pengiriman dibatasi sementara untuk menjaga kuota.</p>{/if}
 {#if form&&'voteError' in form&&form.voteError}<p role="alert" class="notice">{form.voteError}</p>{/if}
 {#each data.posts as post (post.id)}
 <article class="post" data-post-id={post.id} id={'post-'+post.id}><div class="post-head"><span class="avatar" aria-hidden="true">{post.author?.slice(0,1)||'A'}</span><div><a href={"/profile/"+post.authorId}><strong>{post.author}</strong></a>{#if post.authorRole} <span class="badge">{post.authorRole}</span>{/if}<time datetime={post.created_at}>{new Date(post.created_at).toISOString().slice(0,10)}</time></div></div>{#if post.body.startsWith(promotionPrefix)}<PromotionCard info={parsePromotion(post.body)} id={post.id} body={post.body} photo={post.photo_attached} manual={data.mediaMode>=4}/>{:else if post.is_repost}<p class="small muted">Memposting ulang</p>{:else}<LinkedText body={post.body}/><LinkCard id={post.id} body={post.body} isPublic={post.is_public} photo={post.photo_attached} repost={post.is_repost} disabled={data.mediaMode!==0}/>{/if}{#if post.reference}<OriginalCard original={post.original} manual={data.mediaMode>=4}/>{/if}{#if post.poll}<PollCard poll={post.poll} id={post.id} action={voteAction} disabled={data.quotaMode>=3}/>{/if}{#if post.photo_attached&&!post.body.startsWith(promotionPrefix)}<PrivatePhoto id={post.id} manual={data.mediaMode>=4}/>{/if}<p class="small muted">{post.is_public?"Publik (uji)":"Khusus FAM"}</p><div class="feed-actions">{#if post.metric}
 <form method="POST" action={reactionAction}><input type="hidden" name="postId" value={post.id}/><input type="hidden" name="kind" value="like"/><input type="hidden" name="desired" value={post.metric.liked?'no':'yes'}/><button class="feed-action" aria-label={post.metric.liked?"Batalkan suka":"Suka"} aria-pressed={post.metric.liked} disabled={data.quotaMode>=3&&!post.metric.liked}>{post.metric.liked?'♥':'♡'} {post.metric.likes}</button></form>
 <form method="POST" action={reactionAction}><input type="hidden" name="postId" value={post.id}/><input type="hidden" name="kind" value="bookmark"/><input type="hidden" name="desired" value={post.metric.bookmarked?'no':'yes'}/><button class="feed-action" aria-pressed={post.metric.bookmarked} disabled={data.quotaMode>=3&&!post.metric.bookmarked}>{post.metric.bookmarked?'Tersimpan':'Simpan'}</button></form>{/if}
 <span class="small muted">{impressionCounts[post.id]??post.views} tayangan</span><a class="post-action" aria-label="Komentar dan balasan" href={"/app/post/"+post.id}>Komentar dan balasan{post.metric?' · '+post.metric.comments:''}</a><a class="post-action" href={"/app/post/"+post.id+"#post-options"}>Opsi</a></div></article>
 {:else}<p>{data.term?"Tidak ditemukan postingan yang cocok.":"Belum ada postingan."}</p>{/each}
 {#if data.more}<a class="secondary page-links" href={data.more}>Muat postingan lebih lama</a>{/if}
 {:else if data.state==='pending'}<p class="notice">Keanggotaan belum terverifikasi. Beranda tidak dapat diakses.</p>
 {#if data.canApply}<form class="composer" method="POST" action="?/apply">
 <h2>Ajukan keanggotaan</h2><p class="muted">Isi data alumni untuk diperiksa pengurus FAM.</p>
 <label>Nama alumni<input name="name" required minlength="2" maxlength="80"/></label>
 <label>Tahun kelulusan (opsional)<input name="year" type="number" min="1900" max="2100"/></label>
 <label>Angkatan (opsional)<input name="cohort" type="number" min="1" max="999"/></label>
 <label>Kota domisili<input name="city" maxlength="100"/></label>
 <label>Profesi<input name="profession" maxlength="100"/></label>
 {#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}
 <button class="primary compact">Ajukan keanggotaan</button></form>{/if}
 {:else if data.state==='maintenance'}<p class="notice">Komunitas sementara dibatasi untuk menjaga kuota.</p>
 {:else}<p class="notice" role="alert">Beranda belum dapat dimuat. Silakan coba lagi.</p>{/if}
 </section>
 <aside class="right"><h2>FAM FAALUJA</h2><p class="muted">Silaturahmi · Jaringan bisnis · Kerjasama</p></aside>
</main>
