<script lang="ts">
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {data,form}=$props();
 type Comment=(typeof data.comments)[number];
 let tree=$derived.by(()=>{
  const ids=new Set(data.comments.map(c=>c.id));
  const child=new Map<string,Comment[]>();const roots:Comment[]=[];
  for(const c of data.comments){
   if(c.parent_id&&ids.has(c.parent_id)){const list=child.get(c.parent_id)||[];list.push(c);child.set(c.parent_id,list);}
   else roots.push(c);
  }
  for(const list of child.values())list.reverse();
  return {roots,child,ids};
 });
</script>
<svelte:head><title>Diskusi | FAMEDIA uji</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Kembali ke Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion"><p class="eyebrow">POSTINGAN</p><h1>Diskusi alumni</h1>
 <article class="post"><div class="post-head"><span class="avatar">{data.post.author.slice(0,1)}</span><div><strong>{data.post.author}</strong><time datetime={data.post.created_at}>{data.post.created_at.slice(0,10)}</time></div></div><p class="post-body">{data.post.body}</p>{#if data.post.photo_attached}<PrivatePhoto id={data.post.id} manual={data.mediaMode>=4}/>{/if}<p class="small muted">{data.post.is_public?'Publik (uji)':'Khusus FAM'}</p></article>
 {#if data.interactions}
 <div class="reactions" aria-label="Interaksi postingan">
  <form method="POST" action="?/reaction"><input type="hidden" name="kind" value="like"/><input type="hidden" name="desired" value={data.interactions.liked?'no':'yes'}/><button class="secondary compact" type="submit" aria-pressed={data.interactions.liked} disabled={data.quotaMode>=3&&!data.interactions.liked}>{data.interactions.liked?'♥ Disukai':'♡ Suka'} · {data.interactions.likes}</button></form>
  <form method="POST" action="?/reaction"><input type="hidden" name="kind" value="bookmark"/><input type="hidden" name="desired" value={data.interactions.bookmarked?'no':'yes'}/><button class="secondary compact" type="submit" aria-pressed={data.interactions.bookmarked} disabled={data.quotaMode>=3&&!data.interactions.bookmarked}>{data.interactions.bookmarked?'Tersimpan':'Simpan'}</button></form>
 </div>
 {/if}
 {#if form&&'reactionError' in form&&form.reactionError}<p role="alert" class="notice">{form.message}</p>{/if}
 <h2>Komentar</h2>
 {#if form?.draft?.parentId&&!tree.ids.has(form.draft.parentId)}<p class="notice" role="alert">Komentar yang dibalas tidak lagi tampil. Salin draf Anda sebelum memuat ulang.</p><textarea readonly aria-label="Draf balasan yang belum dikirim" value={form.draft.body}></textarea>{/if}
 {#snippet replyForm(parent: string|null, operation:string)}
   <form class="reply-form" method="POST" action={data.actionUrl}>
    <input type="hidden" name="operation" value={form?.draft?.parentId===parent?form.draft.operation:operation}/>
    <input type="hidden" name="parent" value={parent??''}/>
    <label class="small">{parent?'Tulis balasan':'Tulis komentar'}<textarea name="body" required maxlength="4000" rows="2" placeholder={parent?'Balas komentar…':'Tulis komentar…'} value={form?.draft?.parentId===parent?form.draft.body:''}></textarea></label>
    {#if form?.draft?.parentId===parent&&'needsTerms' in form&&form.needsTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
    {#if form?.draft?.parentId===parent&&form.message}<p class="notice" role="alert">{form.message}</p>{/if}
    <button class="primary compact" type="submit">{parent?'Kirim balasan (uji)':'Kirim komentar (uji)'}</button>
   </form>
 {/snippet}
 {#if data.quotaMode<3}{@render replyForm(null,data.operation)}{:else}<p class="notice">Pengiriman dibatasi sementara untuk menjaga kuota.</p>{/if}
 {#snippet commentNode(c:Comment,depth:number)}
 <article class={["comment",depth>0&&"thread-reply"]} id={'comment-'+c.id}>
  {#if depth===0&&c.parent_id&&!tree.ids.has(c.parent_id)}<p class="small muted">Balasan ke komentar yang tidak termuat di halaman ini.</p>{/if}
  <div class="post-head"><span class="avatar small-avatar">{c.author.slice(0,1)}</span><div><strong>{c.author}</strong><time datetime={c.created_at}>{c.created_at.slice(0,10)}</time></div></div>
  <p class="post-body">{c.body}</p>
  {#if c.photo_attached}<p class="small muted">Foto komentar masih dalam tahap integrasi.</p>{/if}
  {#if data.quotaMode<3&&c.body!=='[Komentar dihapus oleh pengelola]'}<details open={form?.draft?.parentId===c.id}><summary>Balas</summary>{@render replyForm(c.id,data.replyOperations[c.id])}</details>{/if}
  {#each tree.child.get(c.id)||[] as child (child.id)}{@render commentNode(child,depth+1)}{/each}
 </article>
 {/snippet}
 {#each tree.roots as c (c.id)}{@render commentNode(c,0)}{:else}<p class="muted">Belum ada komentar.</p>{/each}
 {#if data.more}<a class="secondary" href={data.more}>Muat komentar lebih lama</a>{/if}
 </section></main>
