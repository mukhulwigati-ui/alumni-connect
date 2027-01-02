<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import {enhance} from '$app/forms';
 import {preparePhotoForm} from '#lib/client/photo-form.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import DiscussionPhotoUpload from '#lib/DiscussionPhotoUpload.svelte';
 import {categories,statuses} from '#lib/promotion.ts';
 import type {PromotionDraft} from '#lib/promotion.ts';
 let {data,form}=$props();
 let photoError=$state('');
 type Row=(typeof data.rows)[number];
 const empty:PromotionDraft={name:'',price:'',category:'Kuliner',status:'Tersedia',description:'',number:''};
</script>
<svelte:head><title>UMKM FAM | FAMEDIA</title></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Beranda</a></header>
<main class="admin-shell">
 <div class="admin-hero"><p>FAM FAALUJA · JARINGAN BISNIS</p><h1>UMKM Alumni</h1><p>Temukan produk dan jasa sesama alumni. Perluas jaringan, tumbuhkan bisnis.</p></div>
 <nav class="profile-tabs"><a aria-current={!data.mine?'page':undefined} href="/umkm">Semua usaha</a><a aria-current={data.mine?'page':undefined} href="?mine=yes">Usaha saya</a><a href="/konsul">Konsul</a></nav>
 <form method="GET" action="/umkm" class="market-filter"><input type="hidden" name="mine" value={data.mine?'yes':'no'}/><label>Kategori <select name="category" value={data.category}><option value="">Semua kategori</option>{#each categories as c}<option value={c}>{c}</option>{/each}</select></label><button class="secondary compact">Tampilkan</button></form>
 {#if form?.message}<p class="notice" role="alert">{form.message}</p>{/if}{#if form&&'existingId' in form&&form.existingId}<a href={'/app/post/'+form.existingId}>Buka promosi tersimpan</a>{/if}
 {#snippet fields(d:PromotionDraft)}
 <label>Nama produk atau jasa<input name="name" value={d.name} required maxlength="160"/></label><label>Harga<input name="price" value={d.price} required maxlength="100" placeholder="Contoh: Rp50.000"/></label>
 <label>Kategori<select name="category" value={d.category}>{#each categories as c}<option value={c}>{c}</option>{/each}</select></label><label>Ketersediaan<select name="status" value={d.status}>{#each statuses as s}<option value={s}>{s}</option>{/each}</select></label>
 <label>Deskripsi<textarea name="description" rows="3" maxlength="1700" value={d.description}></textarea></label>
 <label>Nomor WhatsApp usaha<input name="number" type="tel" required maxlength="24" value={d.number}/></label><label class="check-label"><input type="checkbox" name="contactConsent" value="yes" required/> Saya berhak membagikan nomor ini kepada anggota FAM.</label>
 {/snippet}
 <details class="admin-row" open={Boolean(form&&'draft' in form&&form.draft)}><summary>Pasang produk atau jasa</summary>
 <p class="small muted">Promosi hanya untuk anggota FAM. Tidak ada pembayaran atau transaksi di FAMEDIA.</p>
 <form class="composer" method="POST" action="?/create" enctype="multipart/form-data" use:enhance={preparePhotoForm(t=>photoError=t)}>
  <input type="hidden" name="operation" value={form&&'operation' in form?form.operation:data.operation}/>
  {@render fields(form&&'draft' in form&&form.draft?form.draft:empty)}
  <label>Foto produk (opsional)<input type="file" accept="image/jpeg,image/png,image/webp" name="photo"/></label>
  {#if photoError}<p class="notice" role="alert">{photoError}</p>{/if}
  {#if form&&'draft' in form&&form.needsTerms}<label class="check-label"><input name="terms" type="checkbox" value="yes" required/> Saya setuju dengan <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
  <button class="primary compact" disabled={data.quota>=3}>Terbitkan promosi</button>
 </form></details>
 <div class="market-grid">{#each data.rows as row (row.id)}<article class="market-item" id={'product-'+row.id}>
  <PromotionCard info={row.info} id={row.id} body={row.body} photo={row.photo} manual={data.mediaMode>=4}/>
  <div class="market-meta"><a href={'/profile/'+row.authorId}>{row.author}</a><a href={'/app/post/'+row.id}>Detail & diskusi</a></div>
  {#if row.own&&row.info?.category&&row.info.status&&row.info.number}
   <details open={Boolean(form&&'updateId' in form&&form.updateId===row.id)}><summary>Kelola promosi</summary>
    {#if !row.photo}<DiscussionPhotoUpload kind="post" id={row.id} disabled={data.quota>=3}/>{/if}
    <form method="POST" action="?/update" class="profile-edit"><input type="hidden" name="id" value={row.id}/><input type="hidden" name="version" value={row.version}/><input type="hidden" name="kind" value="status"/><input type="hidden" name="status" value={row.info.status==='Tersedia'?'Habis':'Tersedia'}/>
     <label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Konfirmasi ketersediaan.</label>{#if form&&'updateId' in form&&form.updateId===row.id&&form.needsTerms}<label class="check-label"><input name="terms" type="checkbox" value="yes" required/> Setuju ketentuan layanan.</label>{/if}<button class="secondary compact" disabled={data.quota>=3}>Tandai {row.info.status==='Tersedia'?'Habis':'Tersedia'}</button></form>
    <form method="POST" action="?/update" class="profile-edit"><input type="hidden" name="id" value={row.id}/><input type="hidden" name="version" value={row.version}/><input type="hidden" name="kind" value="edit"/>{@render fields({name:row.info.name,price:row.info.price,description:row.info.description,category:row.info.category,status:row.info.status,number:row.info.number})}
     {#if form&&'updateId' in form&&form.updateId===row.id&&form.needsTerms}<label class="check-label"><input name="terms" type="checkbox" value="yes" required/> Setuju ketentuan layanan.</label>{/if}<button class="primary compact" disabled={data.quota>=3}>Simpan perubahan</button></form>
    <a class="small" href={'/profile/'+data.viewer}>Sematkan dari profil saya</a>
   </details>
  {/if}
 </article>{:else}<p>Belum ada promosi pada kategori ini.</p>{/each}</div>
 {#if data.next}<a class="secondary compact" href={data.next}>Promosi lebih lama</a>{/if}
</main>
