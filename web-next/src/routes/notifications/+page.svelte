<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import {notificationLabel} from '#lib/notifications.ts';
 import type {Notice} from '#lib/server/notifications.ts';
 let {data,form}=$props();
 const title=(n:Notice)=>n.kind==='registration'?(n.registration==='approved'?'Alumni baru bergabung':'Pendaftaran anggota baru'):n.kind==='reply'?(n.actor||'Alumni')+' membalas percakapan Anda':(n.actor||'Alumni')+' menyebut Anda';
</script>
<svelte:head><title>Notifikasi uji | FAMEDIA</title></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/>FAMEDIA</a><a class="secondary compact" href="/feed">Beranda</a></header>
<main class="admin-shell notification-shell"><h1>Notifikasi {#if data.unread+data.inbox>0}<span class="notif-count">{notificationLabel(data.unread+data.inbox)}</span>{/if}</h1>
<p class="muted">Aktivitas alumni · pratinjau lokal</p><a class="secondary compact" href="/notifications">Muat ulang</a>
{#if data.inbox>0}<a class="admin-row notif-row" href="/inbox"><span class="notif-icon" aria-hidden="true">✉</span><div><strong>Pesan pribadi baru</strong><p class="small muted">{notificationLabel(data.inbox)} pesan belum dibaca</p></div></a>{/if}
{#if form?.message}<p class="notice" role="alert">{form.message}</p>{/if}
{#if !data.rows.length}<p>Belum ada notifikasi baru.</p>{/if}
{#each [false,true] as read}
 {@const group=data.rows.filter(n=>n.read===read)}
 {#if group.length}<h2>{read?'Sudah dibaca':'Belum dibaca'}</h2>{/if}
 {#each group as n (n.kind+':'+n.id)}
 <article class="admin-row notif-row" class:unread={!n.read}><span class="notif-icon" aria-hidden="true">{n.kind==='registration'?'＋':n.kind==='mention'?'@':'↩'}</span><div class="notif-content"><strong>{title(n)}</strong>
 {#if n.kind==='registration'}<p class="small muted">{n.registration==='approved'?'Terverifikasi otomatis':'Perlu ditinjau'}</p>{:else if n.snippet}<p class="notif-snippet">{n.snippet}</p>{/if}
 <time class="small muted" datetime={n.created}>{n.created.slice(0,10)}</time>
 {#if !n.read&&data.quota<3}<form method="POST" action="?/open"><input type="hidden" name="kind" value={n.kind}/><input type="hidden" name="id" value={n.id}/><button class="secondary compact">Buka dan tandai dibaca</button></form>
 {:else if n.kind==='registration'}<a href="/admin?view=pending">Buka pengelolaan</a>
 {:else}<a href={'/app/post/'+n.postId+(n.commentId?'#comment-'+n.commentId:'')}>Buka postingan</a>{/if}</div></article>
 {/each}
{/each}
<nav class="page-links">{#if data.page>0}<a class="secondary" href={'/notifications?page='+(data.page-1)}>Sebelumnya</a>{/if}{#if data.more&&data.page<9}<a class="secondary" href={'/notifications?page='+(data.page+1)}>Berikutnya</a>{/if}</nav></main>
<style>.notification-shell{max-width:650px}.notif-row{display:flex;gap:12px;align-items:flex-start;text-decoration:none;color:inherit}.notif-row.unread{background:#f0faf5;border-color:#b9dfce}.notif-icon{flex:0 0 38px;height:38px;border-radius:50%;display:grid;place-items:center;background:#dceee5;color:#176747;font-size:20px;font-weight:700}.notif-content{min-width:0;flex:1}.notif-content p{margin:6px 0}.notif-content form{margin-top:8px}.notif-content time{display:block;margin:6px 0}.notif-snippet{overflow-wrap:anywhere;white-space:pre-wrap}.notif-count{font-size:.8rem;background:#176747;color:white;border-radius:20px;padding:3px 8px;vertical-align:middle}</style>
