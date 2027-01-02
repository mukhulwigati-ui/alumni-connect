<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';let {data,form}=$props();</script>
<svelte:head><title>Preferensi privat | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/inbox">‹ Obrolan</a><a href="/feed">Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion"><h1>Blokir dan mute</h1><p class="muted">Preferensi ini hanya milik Anda.</p>
 {#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}
 {#each data.preferences as p (p.target_id+':'+p.kind)}
 <article class="member-row"><div class="member-info"><strong>{p.name}</strong><p class="small muted">{p.kind==='block'?'Diblokir':'Dibisukan'}</p></div><form method="POST" action="?/remove"><input type="hidden" name="target" value={p.target_id}/><input type="hidden" name="kind" value={p.kind}/><button class="secondary compact">{p.kind==='block'?'Buka blokir':'Batalkan mute'}</button></form></article>
 {:else}<p>Belum ada preferensi.</p>{/each}
<nav class="page-links">{#if data.page>0}<a class="secondary" href={'?page='+(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a class="secondary" href={'?page='+(data.page+1)}>Berikutnya</a>{/if}</nav></section></main>
