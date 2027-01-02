<script lang="ts">
 import type {Original} from '#lib/server/interactions.ts';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {original,manual=false}:{original:Original|null;manual?:boolean}=$props();
</script>
<div class="original-card">
 {#if original}
 <a href={'/profile/'+original.authorId}><strong>{original.author}</strong></a>
 <p class="post-body">{original.body}</p>
 {#if original.photo_attached}<PrivatePhoto id={original.id} {manual}/>{/if}
 <a class="small" href={'/post/'+original.id}>Buka postingan asli</a>
 {:else}<p class="muted small">Postingan asli tidak tersedia.</p>{/if}
</div>
