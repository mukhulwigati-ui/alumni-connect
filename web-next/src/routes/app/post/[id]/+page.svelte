<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import ImpressionTracker from '#lib/ImpressionTracker.svelte';
 import LinkedText from '#lib/LinkedText.svelte';
 import LinkCard from '#lib/LinkCard.svelte';
 import YoutubeAttachment from '#lib/YoutubeAttachment.svelte';
 import MentionEditor from '#lib/MentionEditor.svelte';
 import {enhance} from '$app/forms';
 import {preparePhotoForm} from '#lib/client/photo-form.ts';
 import DiscussionPhotoUpload from '#lib/DiscussionPhotoUpload.svelte';
 import PollCard from '#lib/PollCard.svelte';
 import OriginalCard from '#lib/OriginalCard.svelte';
 import {parsePromotion,promotionPrefix} from '#lib/promotion.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {data,form}=$props();
 let postCounts=$state<Record<string,number>>({}),commentCounts=$state<Record<string,number>>({});
 let photoErrors=$state<Record<string,string>>({});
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
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Kembali ke Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion"><p class="eyebrow">POSTINGAN</p><h1>Diskusi alumni</h1>
 <ImpressionTracker kind="post" ids={data.post.own?[]:[data.post.id]} quota={data.quotaMode} onCounts={v=>postCounts=v}/>
 <ImpressionTracker kind="comment" ids={data.comments.filter(c=>!c.own&&c.body!=='[Komentar dihapus oleh pengelola]').map(c=>c.id)} quota={data.quotaMode} onCounts={v=>commentCounts=v}/>
 <article class="post" data-impression-post={data.post.id}><div class="post-head"><span class="avatar">{data.post.author.slice(0,1)}</span><div><a href={'/profile/'+data.post.authorId}><strong>{data.post.author}</strong></a><time datetime={data.post.created_at}>{data.post.created_at.slice(0,10)}</time></div></div>{#if data.post.body.startsWith(promotionPrefix)}<PromotionCard info={parsePromotion(data.post.body)} id={data.post.id} body={data.post.body} photo={data.post.photo_attached} manual={data.mediaMode>=4}/>{:else if data.post.is_repost}<p class="small muted">Memposting ulang</p>{:else}<LinkedText body={data.post.body}/>{#key data.post.body}<YoutubeAttachment body={data.post.body}/>{/key}<LinkCard id={data.post.id} body={data.post.body} isPublic={data.post.is_public} photo={data.post.photo_attached} repost={data.post.is_repost} disabled={data.quotaMode>=3||data.mediaMode!==0}/>{/if}{#if data.post.reference}<OriginalCard original={data.post.original} manual={data.mediaMode>=4}/>{/if}{#if data.post.poll}<div id="poll"><PollCard poll={data.post.poll} id={data.post.id} action="?/vote" disabled={data.quotaMode>=3}/>{#if form&&'voteError' in form&&form.voteError}<p class="notice" role="alert">{form.voteError}</p>{/if}</div>{/if}{#if data.post.photo_attached&&!data.post.body.startsWith(promotionPrefix)}<PrivatePhoto id={data.post.id} manual={data.mediaMode>=4}/>{/if}{#if data.post.own&&!data.post.is_repost&&!data.post.photo_attached&&data.quotaMode<3}<details><summary>Tambahkan foto</summary><DiscussionPhotoUpload kind="post" id={data.post.id}/></details>{/if}<p class="small muted">{data.post.is_public?'Publik (uji)':'Khusus FAM'} · {postCounts[data.post.id]??data.post.views} tayangan</p></article>
 {#if data.interactions}
 <div class="reactions" aria-label="Interaksi postingan">
  <form method="POST" action="?/reaction"><input type="hidden" name="kind" value="like"/><input type="hidden" name="desired" value={data.interactions.liked?'no':'yes'}/><button class="secondary compact" type="submit" aria-pressed={data.interactions.liked} disabled={data.quotaMode>=3&&!data.interactions.liked}>{data.interactions.liked?'♥ Disukai':'♡ Suka'} · {data.interactions.likes}</button></form>
  <form method="POST" action="?/reaction"><input type="hidden" name="kind" value="bookmark"/><input type="hidden" name="desired" value={data.interactions.bookmarked?'no':'yes'}/><button class="secondary compact" type="submit" aria-pressed={data.interactions.bookmarked} disabled={data.quotaMode>=3&&!data.interactions.bookmarked}>{data.interactions.bookmarked?'Tersimpan':'Simpan'}</button></form>
 </div>
 {/if}
 <section class="post-options" id="post-options"><h2>Opsi postingan</h2>{#if !data.post.own}<a href={'/profile/'+data.post.authorId}>Kontrol interaksi dengan alumni ini</a>{/if}{#if data.post.own&&data.post.body.startsWith(promotionPrefix)}<a href={"/umkm?mine=yes#product-"+data.post.id}>Kelola promosi UMKM</a>{/if}
 {#if !data.post.is_repost||data.post.original}<details open={Boolean(form&&'shareError' in form&&form.shareError)}><summary>Repost atau kutip</summary>
 {#if form&&'shareError' in form&&form.shareError}<p class="notice" role="alert">{form.shareError}</p>{/if}
 <form method="POST" action="?/share"><input type="hidden" name="operation" value={form&&'shareDraft' in form&&form.shareDraft?.kind==='repost'?form.shareDraft.operation:data.repostOperation}/>
 {#if form&&'shareDraft' in form&&form.shareDraft?.kind==='repost'&&form.shareTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui ketentuan layanan.</label>{/if}<button class="secondary compact" name="kind" value="repost" disabled={data.quotaMode>=3}>Repost</button></form>
 <form method="POST" action="?/share"><input type="hidden" name="operation" value={form&&'shareDraft' in form&&form.shareDraft?.kind==='quote'?form.shareDraft.operation:data.quoteOperation}/><MentionEditor label="Kutip postingan" maxlength={2000} rows={3} required value={form&&'shareDraft' in form?form.shareDraft?.body??'':''}/>
 {#if form&&'shareDraft' in form&&form.shareDraft?.kind==='quote'&&form.shareTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui ketentuan layanan.</label>{/if}<button name="kind" value="quote" class="secondary compact" disabled={data.quotaMode>=3}>Kutip postingan</button></form>
 </details>{/if}
 {#if form&&'manageError' in form&&form.manageError}<p class="notice" role="alert">{form.message}</p>{/if}
 {#if form&&'manageSuccess' in form}<p class="notice" role="status">{form.manageSuccess}</p>{/if}
 {#if data.post.own&&!data.post.is_repost&&!data.post.original_post_id&&!data.post.body.startsWith('[UMKM FAM]')}
 <details open={Boolean(form&&'editDraft' in form&&form.editDraft!==undefined)}><summary>Edit postingan</summary><form method="POST" action="?/manage"><input type="hidden" name="kind" value="edit"/><MentionEditor label="Isi postingan" required maxlength={5000} rows={4} value={form&&'editDraft' in form&&form.editDraft!==undefined?form.editDraft:data.post.body}/>
 {#if form&&'manageTerms' in form&&form.manageTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui ketentuan layanan.</label>{/if}
 <button class="secondary compact" disabled={data.quotaMode>=3}>Simpan perubahan</button></form></details>
 <details open={Boolean(form&&'manageTerms' in form&&form.manageTerms&&!('editDraft' in form&&form.editDraft!==undefined))}><summary>Ubah audiens</summary><form method="POST" action="?/manage"><input type="hidden" name="kind" value="visibility"/>
 {#if data.post.is_public}<input type="hidden" name="audience" value="private"/><p class="small muted">Postingan akan kembali khusus FAM. Salinan yang sudah disimpan orang lain mungkin tetap ada.</p><button class="secondary compact">Jadikan khusus FAM</button>
 {:else}<input type="hidden" name="audience" value="public"/><label class="check-label"><input type="checkbox" name="publicConsent" value="yes" required/> Saya memiliki izin untuk mempublikasikan username, isi dan foto. Siapa saja dapat melihatnya dan layanan lain dapat menyimpan salinannya.</label>
 {#if form&&'manageTerms' in form&&form.manageTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui ketentuan layanan.</label>{/if}
 <button class="secondary compact" disabled={data.quotaMode>=3}>Jadikan publik</button>{/if}</form></details>
 {/if}
 {#if data.canDelete}<details><summary>Hapus postingan</summary><form method="POST" action="?/manage"><input type="hidden" name="kind" value="delete"/><label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Hapus postingan ini secara permanen.</label><button class="secondary compact">Hapus postingan</button></form></details>{/if}
 {#if !data.post.own}<details><summary>Laporkan postingan</summary><form method="POST" action="?/manage"><input type="hidden" name="kind" value="report"/><label>Alasan<textarea name="reason" maxlength="500" required rows="2"></textarea></label><button class="secondary compact">Kirim laporan</button></form></details>{/if}
 </section>
 {#if form&&'reactionError' in form&&form.reactionError}<p role="alert" class="notice">{form.message}</p>{/if}
 {#if form?.message&&!form.draft&&!("reactionError" in form)}<p class="notice" role="alert">{form.message}</p>{/if}
 <h2>Komentar</h2>
 {#if form?.draft?.parentId&&!tree.ids.has(form.draft.parentId)}<p class="notice" role="alert">Komentar yang dibalas tidak lagi tampil. Salin draf Anda sebelum memuat ulang.</p><textarea readonly aria-label="Draf balasan yang belum dikirim" value={form.draft.body}></textarea>{/if}
 {#snippet replyForm(parent: string|null, operation:string)}
   <form class="reply-form" method="POST" enctype="multipart/form-data" action={data.actionUrl} use:enhance={preparePhotoForm(text=>photoErrors[operation]=text)}>
    <input type="hidden" name="operation" value={form?.draft?.parentId===parent?form.draft.operation:operation}/>
    <input type="hidden" name="parent" value={parent??''}/>
    <MentionEditor label={parent?'Tulis balasan':'Tulis komentar'} maxlength={4000} rows={2} placeholder={parent?'Balas komentar…':'Tulis komentar…'} value={form?.draft?.parentId===parent?form.draft.body:''}/>
    <label class="small">Foto (opsional)<input type="file" name="photo" accept="image/jpeg,image/png,image/webp"/></label>{#if photoErrors[operation]}<p class="notice" role="alert">{photoErrors[operation]}</p>{/if}
    {#if form?.draft?.parentId===parent&&'needsTerms' in form&&form.needsTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya menyetujui <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
    {#if form?.draft?.parentId===parent&&form.message}<p class="notice" role="alert">{form.message}</p>{/if}
    <button class="primary compact" type="submit">{parent?'Kirim balasan (uji)':'Kirim komentar (uji)'}</button>
   </form>
 {/snippet}
 {#if data.quotaMode<3}{@render replyForm(null,data.operation)}{:else}<p class="notice">Pengiriman dibatasi sementara untuk menjaga kuota.</p>{/if}
 {#snippet commentNode(c:Comment,depth:number)}
 <article class={["comment",depth>0&&"thread-reply"]} id={'comment-'+c.id}>
  {#if depth===0&&c.parent_id&&!tree.ids.has(c.parent_id)}<p class="small muted">Balasan ke komentar yang tidak termuat di halaman ini.</p>{/if}
  <div data-impression-comment={c.id}><div class="post-head"><span class="avatar small-avatar">{c.author.slice(0,1)}</span><div><strong>{c.author}</strong><time datetime={c.created_at}>{c.created_at.slice(0,10)}</time></div></div>
  {#if c.body!=="📷 Foto belum tersedia"||!c.photo_attached}<LinkedText body={c.body}/>{/if}
  {#if c.photo_attached&&c.body!=="[Komentar dihapus oleh pengelola]"}<PrivatePhoto kind="comment" id={c.id} manual={data.mediaMode>=4}/>{:else if c.own&&c.body!=="[Komentar dihapus oleh pengelola]"&&data.quotaMode<3}<details><summary>Tambahkan foto</summary><DiscussionPhotoUpload kind="comment" id={c.id}/></details>{/if}
  <span class="small muted">{commentCounts[c.id]??c.views} tayangan</span></div>
  {#if data.quotaMode<3&&c.body!=='[Komentar dihapus oleh pengelola]'}<details open={form?.draft?.parentId===c.id}><summary>Balas</summary>{@render replyForm(c.id,data.replyOperations[c.id])}</details>{/if}
  {#each tree.child.get(c.id)||[] as child (child.id)}{@render commentNode(child,depth+1)}{/each}
 </article>
 {/snippet}
 {#each tree.roots as c (c.id)}{@render commentNode(c,0)}{:else}<p class="muted">Belum ada komentar.</p>{/each}
 {#if data.more}<a class="secondary" href={data.more}>Muat komentar lebih lama</a>{/if}
 </section></main>
