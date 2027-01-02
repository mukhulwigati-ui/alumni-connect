<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import MemberPhoto from '#lib/MemberPhoto.svelte';
 let {data}=$props();
</script>
<svelte:head><title>Inbox privat | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion"><div class="inbox-heading"><div><h1>Obrolan</h1><p class="muted small">{data.unread===null?'Pesan pribadi':data.unread+' pesan belum dibaca'}</p></div><a class="secondary compact" href="/directory">+ Pesan</a></div>
 <p class="small muted">Pesan pribadi hanya untuk peserta percakapan. Teks dan emoji saja.</p>
 <nav class="profile-tabs"><a href="/inbox">Perbarui</a><a href="/inbox/preferences">Kelola blokir/mute</a></nav>
 {#each data.threads as thread (thread.peer)}
  <article class="member-row"><MemberPhoto id={thread.peer} kind="avatar" label={thread.display_name} available={thread.hasAvatar}/><a class="member-info thread-link" href={'/inbox/'+thread.peer}><strong>{thread.display_name}</strong><div class="muted small">{new Date(thread.latest_at).toLocaleDateString('id-ID',{year:'numeric',month:'short',day:'numeric',timeZone:'Asia/Jakarta'})}</div></a>{#if thread.unread}<span class="unread-badge">{thread.unread}</span>{/if}</article>
 {:else}<p class="muted">Belum ada obrolan. Buka profil teman alumni untuk memulai.</p>{/each}
 <nav class="page-links">{#if data.page>0}<a class="secondary" href={'?page='+(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a class="secondary" href={'?page='+(data.page+1)}>Berikutnya</a>{/if}</nav>
 </section></main>
