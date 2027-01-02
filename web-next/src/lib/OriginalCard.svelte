<script lang="ts">
 import LinkedText from '#lib/LinkedText.svelte';
 import YoutubeAttachment from '#lib/YoutubeAttachment.svelte';
 import type {Original} from '#lib/server/interactions.ts';
 import {parsePromotion,promotionPrefix} from '#lib/promotion.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {original,manual=false}:{original:Original|null;manual?:boolean}=$props();
</script>
<div class="original-card">
 {#if original}
 <a href={'/profile/'+original.authorId}><strong>{original.author}</strong></a>
 {#if original.body.startsWith(promotionPrefix)}<PromotionCard info={parsePromotion(original.body)} id={original.id} body={original.body} photo={original.photo_attached} {manual}/>{:else}<LinkedText body={original.body}/>{#key original.body}<YoutubeAttachment body={original.body}/>{/key}{#if original.photo_attached}<PrivatePhoto id={original.id} {manual}/>{/if}{/if}
 <a class="small" href={'/app/post/'+original.id}>Buka postingan asli</a>
 {:else}<p class="muted small">Postingan asli tidak tersedia.</p>{/if}
</div>
