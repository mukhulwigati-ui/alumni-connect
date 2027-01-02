<script lang="ts">
 import ImpressionTracker from '#lib/ImpressionTracker.svelte';
 import LinkedText from '#lib/LinkedText.svelte';
 import type {ProfileDiscussion} from '#lib/server/profile-discussion.ts';
 import MentionEditor from '#lib/MentionEditor.svelte';
 import {enhance} from '$app/forms';
 import {preparePhotoForm} from '#lib/client/photo-form.ts';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 import DiscussionPhotoUpload from '#lib/DiscussionPhotoUpload.svelte';
 type Draft={postId:string;parentId:string|null;operation:string;body:string};
 let {discussion,base,action,close,quota,mediaMode,draft,message,needsTerms}:{discussion:ProfileDiscussion;base:string;action:string;close:string;quota:number;mediaMode:number;draft?:Draft|null;message?:string;needsTerms?:boolean}=$props();
 let commentCounts=$state<Record<string,number>>({});
 let errors=$state<Record<string,string>>({});
 type Comment=(typeof discussion.comments)[number];
 let tree=$derived.by(()=>{const ids=new Set(discussion.comments.map(r=>r.id)),roots:Comment[]=[],children=new Map<string,Comment[]>();for(const r of discussion.comments){if(r.parent_id&&ids.has(r.parent_id)&&r.parent_id!==r.id){const list=children.get(r.parent_id)||[];list.push(r);children.set(r.parent_id,list);}else roots.push(r);}for(const list of children.values())list.reverse();return {roots,children};});
 let more=$derived(discussion.more?base+'&'+new URLSearchParams(discussion.more):null);
 const match=(parent:string|null)=>draft?.postId===discussion.id&&draft.parentId===parent;
</script>
<ImpressionTracker kind="comment" ids={discussion.comments.filter(c=>!c.own&&c.body!=='[Komentar dihapus oleh pengelola]').map(c=>c.id)} {quota} onCounts={v=>commentCounts=v}/>
<section class="inline-discussion" id={'inline-'+discussion.id}>
 <header class="discussion-heading"><strong>Diskusi postingan</strong><a href={close}>Tutup komentar</a></header>
 {#if message&&draft?.postId===discussion.id}<p class="notice" role="alert">{message}</p>{/if}
 {#snippet editor(parent:string|null,operation:string)}
 <form class="reply-form" method="POST" enctype="multipart/form-data" action={action} use:enhance={preparePhotoForm(text=>errors[operation]=text)}>
  <input type="hidden" name="postId" value={discussion.id}/><input type="hidden" name="parent" value={parent??''}/><input type="hidden" name="operation" value={match(parent)?draft?.operation:operation}/>
  <MentionEditor label={parent?'Tulis balasan':'Tulis komentar'} rows={2} maxlength={4000} value={match(parent)?draft?.body??'':''}/>
  <label>Foto (opsional)<input type="file" name="photo" accept="image/jpeg,image/png,image/webp"/></label>
  {#if errors[operation]}<p class="notice" role="alert">{errors[operation]}</p>{/if}
  {#if match(parent)&&needsTerms}<label class="check-label"><input type="checkbox" name="terms" value="yes" required/> Saya setuju dengan <a href="https://famedia.web.id/ketentuan/" target="_blank" rel="noreferrer">ketentuan layanan</a>.</label>{/if}
  <button class="primary compact">{parent?'Kirim balasan':'Kirim komentar'}</button>
 </form>
 {/snippet}
 {#if quota<3}{@render editor(null,discussion.op)}{/if}
 {#snippet node(c:Comment,depth:number)}
 <article class={['comment',depth>0&&'thread-reply']} id={'inline-comment-'+c.id}>
  <div data-impression-comment={c.id}><div class="post-head"><span class="avatar small-avatar">{c.author.slice(0,1)}</span><div><strong>{c.author}</strong><time>{c.created_at.slice(0,10)}</time></div></div>
  {#if c.body!=='📷 Foto belum tersedia'||!c.photo_attached}<LinkedText body={c.body}/>{/if}
  {#if c.photo_attached&&c.body!=='[Komentar dihapus oleh pengelola]'}<PrivatePhoto kind="comment" id={c.id} manual={mediaMode>=4}/>{:else if c.own&&c.body!=='[Komentar dihapus oleh pengelola]'&&quota<3}<details><summary>Tambahkan foto</summary><DiscussionPhotoUpload kind="comment" id={c.id}/></details>{/if}
  <span class="small muted">{commentCounts[c.id]??c.views} tayangan</span></div>
  {#if quota<3&&c.body!=='[Komentar dihapus oleh pengelola]'}<details open={match(c.id)}><summary>Balas</summary>{@render editor(c.id,discussion.replyOps[c.id])}</details>{/if}
  {#if depth<29}{#each tree.children.get(c.id)||[] as child (child.id)}{@render node(child,depth+1)}{/each}{/if}
 </article>
 {/snippet}
 {#each tree.roots as root (root.id)}{@render node(root,0)}{:else}<p class="muted">Belum ada komentar.</p>{/each}
 {#if more}<a class="secondary compact" href={more}>Komentar lebih lama</a>{/if}
 <a class="small" href={'/app/post/'+discussion.id}>Buka diskusi lengkap</a>
</section>
