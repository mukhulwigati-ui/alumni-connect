<script lang="ts">
 import OriginalCard from '#lib/OriginalCard.svelte';
 import {parsePromotion,promotionPrefix} from '#lib/promotion.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {data}=$props();
</script>
<svelte:head><title>Postingan tersimpan | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion"><h1>Postingan tersimpan</h1><p class="muted">Hanya Anda yang dapat melihat daftar ini.</p>
 {#each data.posts as post (post.id)}
  <article class="post"><a href={"/profile/"+post.author_id}><strong>{post.author}</strong></a>{#if post.body.startsWith(promotionPrefix)}<PromotionCard info={parsePromotion(post.body)} id={post.id} body={post.body} photo={post.photo_attached} manual={data.mediaMode>=4}/>{:else if post.is_repost}<p class="small muted">Memposting ulang</p>{:else}<p class="post-body">{post.body}</p>{/if}{#if post.reference}<OriginalCard original={post.original} manual={data.mediaMode>=4}/>{/if}{#if post.poll}<p class="small muted">Polling · buka postingan untuk memilih atau melihat hasil.</p>{/if}{#if post.photo_attached&&!post.body.startsWith(promotionPrefix)}<PrivatePhoto id={post.id} manual={data.mediaMode>=4}/>{/if}<a class="post-action" href={"/app/post/"+post.id}>Buka postingan</a></article>
 {:else}<p class="muted">Belum ada postingan tersimpan.</p>{/each}
 <nav class="page-links">{#if data.page>0}<a class="secondary" href={'?page='+(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a class="secondary" href={'?page='+(data.page+1)}>Berikutnya</a>{/if}</nav>
</section></main>
