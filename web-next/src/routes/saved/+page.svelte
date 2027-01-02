<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import ImpressionTracker from '#lib/ImpressionTracker.svelte';
 import PollCard from '#lib/PollCard.svelte';
 import LinkedText from '#lib/LinkedText.svelte';
 import LinkCard from '#lib/LinkCard.svelte';
 import YoutubeAttachment from '#lib/YoutubeAttachment.svelte';
 import OriginalCard from '#lib/OriginalCard.svelte';
 import {parsePromotion,promotionPrefix} from '#lib/promotion.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {data,form}=$props();
 let counts=$state<Record<string,number>>({});
</script>
<svelte:head><title>Postingan tersimpan | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion"><h1>Postingan tersimpan</h1><p class="muted">Hanya Anda yang dapat melihat daftar ini.</p>
 {#if form?.message}<p class="notice" role="alert">{form.message}</p>{/if}
 <ImpressionTracker kind="post" ids={data.posts.filter(p=>!p.own).map(p=>p.id)} quota={data.quota} onCounts={v=>counts=v}/>
 {#each data.posts as post (post.id)}
  <article class="post" data-impression-post={post.id}><a href={"/profile/"+post.author_id}><strong>{post.author}</strong></a>{#if post.role} <span class="badge">{post.role}</span>{/if}{#if post.body.startsWith(promotionPrefix)}<PromotionCard info={parsePromotion(post.body)} id={post.id} body={post.body} photo={post.photo_attached} manual={data.mediaMode>=4}/>{:else if post.is_repost}<p class="small muted">Memposting ulang</p>{:else}<LinkedText body={post.body}/>{#key post.body}<YoutubeAttachment body={post.body}/>{/key}<LinkCard id={post.id} body={post.body} isPublic={post.is_public} photo={post.photo_attached} repost={post.is_repost} disabled={data.mediaMode!==0}/>{/if}{#if post.reference}<OriginalCard original={post.original} manual={data.mediaMode>=4}/>{/if}{#if post.poll}<PollCard poll={post.poll} id={post.id} action={'?/vote&page='+data.page} disabled={data.quota>=3}/>{/if}{#if post.photo_attached&&!post.body.startsWith(promotionPrefix)}<PrivatePhoto id={post.id} manual={data.mediaMode>=4}/>{/if}<div class="feed-actions">{#if post.metric}<form method="POST" action={'?/react&page='+data.page}><input type="hidden" name="postId" value={post.id}/><input type="hidden" name="kind" value="like"/><input type="hidden" name="desired" value={post.metric.liked?'no':'yes'}/><button class="feed-action" aria-pressed={post.metric.liked} disabled={data.quota>=3&&!post.metric.liked}>{post.metric.liked?'♥':'♡'} {post.metric.likes}</button></form>{/if}
  <form method="POST" action={'?/react&page='+data.page}><input type="hidden" name="postId" value={post.id}/><input type="hidden" name="kind" value="bookmark"/><input type="hidden" name="desired" value="no"/><button class="feed-action">Hapus dari tersimpan</button></form>
  <span class="small muted">{counts[post.id]??post.views} tayangan</span><a class="post-action" href={"/app/post/"+post.id}>Komentar{post.metric?' · '+post.metric.comments:''}</a></div></article>
 {:else}<p class="muted">Belum ada postingan tersimpan.</p>{/each}
 <nav class="page-links">{#if data.page>0}<a class="secondary" href={'?page='+(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a class="secondary" href={'?page='+(data.page+1)}>Berikutnya</a>{/if}</nav>
</section></main>
