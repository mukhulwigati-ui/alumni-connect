<script lang="ts">
 import type {Promotion} from '#lib/promotion.ts';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 let {info,id,body,photo=false,manual=false}:{info:Promotion|null;id:string;body:string;photo?:boolean;manual?:boolean}=$props();
</script>
{#if info}
 <div class="promotion-card">
 {#if photo}<div class="promotion-photo"><PrivatePhoto {id} {manual}/></div>{/if}
 <div class="promotion-content">
 <div class="promotion-tags">{#if info.category}<span>{info.category}</span>{/if}{#if info.status}<span class={info.status==='Habis'?'out':''}>{info.status}</span>{/if}</div>
 <h2>{info.name}</h2><p class="promotion-price">{info.price}</p>{#if info.description}<p class="post-body">{info.description}</p>{/if}
 {#if info.contact}<a class="promotion-contact" href={info.contact} rel="noreferrer noopener" target="_blank">Hubungi penjual via WhatsApp ↗</a>{/if}
 </div></div>
{:else}<p class="post-body">{body}</p>{#if photo}<PrivatePhoto {id} {manual}/>{/if}{/if}
