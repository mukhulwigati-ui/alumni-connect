<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import MemberPhoto from '#lib/MemberPhoto.svelte';
 let {data}=$props();
 function pageUrl(page:number){return '?'+new URLSearchParams({q:data.q,filter:data.filter,page:String(page)});}
</script>
<svelte:head><title>Direktori Alumni | FAMEDIA</title><meta name="robots" content="noindex,nofollow,noarchive,nosnippet"/></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Beranda</a></header>
<main class="feed-shell"><section class="timeline discussion"><h1>Teman Alumni</h1><p class="muted">Cari teman satu pondok, angkatan, kota atau profesi.</p>
 <form class="directory-search" method="GET"><label for="filter">Cari berdasarkan</label><select name="filter" id="filter" value={data.filter}><option value="all">Nama, kota, profesi, username</option><option value="cohort">Angkatan</option><option value="graduation">Tahun kelulusan</option></select>
 <label for="search">Kata pencarian</label><input type="search" name="q" id="search" placeholder="Nama atau @username" value={data.q} maxlength="80"/><button class="primary compact">Cari</button></form>
 {#if data.invalid}<p role="alert" class="notice">Kata pencarian tidak valid.</p>{/if}
 {#each data.members as m (m.user_id)}
 <article class="member-row"><MemberPhoto id={m.user_id} kind="avatar" label={m.display_name} available={m.hasAvatar}/><div class="member-info"><a href={'/profile/'+m.user_id}><strong>{m.display_name}</strong></a>{#if m.role}<span class="role-badge">{m.role}</span>{/if}<div class="muted small">@{m.mention_handle||'alumni'}</div><div class="muted small">{[m.city,m.profession,m.cohort_number?'Angkatan '+m.cohort_number:null,m.graduation_year?'Lulus '+m.graduation_year:null].filter(Boolean).join(' · ')}</div></div></article>
 {:else}<p class="muted">Tidak ada alumni yang cocok.</p>{/each}
 <nav class="page-links">{#if data.page>0}<a class="secondary" href={pageUrl(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a class="secondary" href={pageUrl(data.page+1)}>Berikutnya</a>{/if}</nav>
 </section></main>
