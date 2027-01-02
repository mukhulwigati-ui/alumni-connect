<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import BulletinPhoto from '#lib/BulletinPhoto.svelte';
 import BulletinUpload from '#lib/BulletinUpload.svelte';
 let {data,form}=$props();
 const local=(v:string|null|undefined)=>v?new Date(Date.parse(v)+7*3600000).toISOString().slice(0,16):'';
 const stamp=(v:string)=>new Intl.DateTimeFormat('id-ID',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Jakarta'}).format(new Date(v))+' WIB';
 type Row=(typeof data.rows)[number];
</script>
<svelte:head><title>{data.title} | FAMEDIA</title></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Beranda</a></header>
<main class="admin-shell bulletin-shell"><div class="admin-hero"><p>FAM FAALUJA</p><h1>{data.title}</h1><p>Informasi resmi dan kegiatan untuk alumni.</p></div>
<nav class="profile-tabs admin-nav"><a href="/bulletin/announcement" aria-current={data.kind==='announcement'?'page':undefined}>Pengumuman</a><a href="/bulletin/agenda" aria-current={data.kind==='agenda'?'page':undefined}>Agenda Alumni</a>{#if data.admin}<a href="/admin">Pengelolaan</a>{/if}</nav>
{#if data.kind==='agenda'}<nav class="profile-tabs"><a href="?past=no" aria-current={!data.past?'page':undefined}>Mendatang</a><a href="?past=yes" aria-current={data.past?'page':undefined}>Sudah berlalu</a></nav>{/if}
{#if form?.message}<p class="notice" role="alert">{form.message}</p>{/if}
{#snippet editor(row:Row|null)}
 {@const draft=form&&'draft' in form&&form.draft&&String(form.draft.id)===String(row?.id??'')?form.draft:null}
 <form class="composer" method="POST" action="?/save">
  <input type="hidden" name="id" value={row?.id??''}/>
  <label>Judul<input name="title" required maxlength="160" value={draft?.title??row?.title??''}/></label>
  <label>Isi<textarea rows="4" name="body" required maxlength="5000" value={draft?.body??row?.body??''}></textarea></label>
  {#if data.kind==='agenda'}<label>Lokasi<input name="location" required maxlength="200" value={draft?.location??row?.location??''}/></label><label>Mulai (WIB)<input name="starts_at" type="datetime-local" required value={draft?.starts_at??local(row?.starts_at)}/></label><label>Selesai (opsional, WIB)<input name="ends_at" type="datetime-local" value={draft?.ends_at??local(row?.ends_at)}/></label>{/if}
  {#if form&&'needsTerms' in form&&form.needsTerms}<label class="check-label"><input name="terms" type="checkbox" required value="yes"/> Saya setuju dengan <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
  <button class="primary compact" disabled={data.quota>=3}>{row?'Simpan perubahan':'Simpan '+data.title}</button>
 </form>
{/snippet}
{#if data.admin}
<details class="admin-row" open={Boolean(form&&'draft' in form&&form.draft&&!form.draft.id)}><summary>Buat {data.title}</summary><p class="small muted">Simpan teks dulu, lalu tambahkan foto bila diperlukan.</p>{@render editor(null)}</details>
{/if}
{#each data.rows as row (row.id)}
 <article class="admin-row bulletin-card"><h2>{row.title}</h2><p class="small muted">{data.kind==='agenda'&&row.starts_at?stamp(row.starts_at)+(row.ends_at?' – '+stamp(row.ends_at):''):stamp(row.created_at)}</p>
 {#if row.location}<p><strong>Lokasi:</strong> {row.location}</p>{/if}
 <p class="post-body">{row.body}</p>
 {#if row.photo_key}<BulletinPhoto kind={data.kind} id={row.id} version={row.photo_key} manual={data.manual}/>{/if}
 {#if data.admin}<details open={Boolean(form&&'draft' in form&&form.draft?.id===row.id)}><summary>Edit dan kelola foto</summary>
 {@render editor(row)}
 <BulletinUpload kind={data.kind} id={row.id} previous={row.photo_key} disabled={data.quota>=3}/>
 <form method="POST" action="?/remove" class="admin-action"><input type="hidden" name="id" value={row.id}/><input type="hidden" name="key" value={row.photo_key??''}/><label class="check-label"><input name="confirm" type="checkbox" value="yes" required/> Konfirmasi penghapusan (data uji).</label><div class="admin-buttons">{#if row.photo_key}<button class="secondary compact" name="scope" value="photo" disabled={data.quota>=3}>Hapus foto saja</button>{/if}<button class="secondary compact" name="scope" value="entry" disabled={data.quota>=3}>Hapus {data.title}</button></div></form>
 </details>{/if}
 </article>
{:else}<p class="notice">Belum ada {data.title.toLowerCase()}.</p>{/each}
<nav class="page-links">{#if data.page>0}<a href={'?past='+(data.past?'yes':'no')+'&page='+(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a href={'?past='+(data.past?'yes':'no')+'&page='+(data.page+1)}>Berikutnya</a>{/if}</nav>
</main>
