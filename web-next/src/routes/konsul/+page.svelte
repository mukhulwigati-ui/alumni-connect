<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import {parsePromotion,promotionPrefix} from '#lib/promotion.ts';
 import PromotionCard from '#lib/PromotionCard.svelte';
 import MemberPhoto from '#lib/MemberPhoto.svelte';
 import PrivatePhoto from '#lib/PrivatePhoto.svelte';
 import {konsulTabs} from '#lib/konsul.ts';
 let {data}=$props();
 const href=(tab:string)=>'?'+new URLSearchParams({city:data.city||'',tab});
 const pageLink=(page:number)=>'?'+new URLSearchParams({...(data.city?{city:data.city,tab:data.tab}:{q:data.q}),page:String(page)});
</script>
<svelte:head><title>{data.city?'Konsul '+data.title:'Konsul'} | FAMEDIA</title></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Beranda</a></header>
<main class="admin-shell">
 <div class="admin-hero"><p>FAM FAALUJA · KONSUL</p><h1>{data.city?'Konsul '+data.title:'Jelajahi Konsul'}</h1><p>Temukan alumni, kegiatan dan jaringan usaha berdasarkan domisili.</p></div>
 {#if !data.city}
 <form class="feed-search" method="GET" action="/konsul"><label for="city-search">Cari daerah</label><div><input id="city-search" name="q" maxlength="80" value={data.q} placeholder="Contoh: Jepara"/><button class="secondary compact">Cari</button></div></form>
 <p class="muted small">Berdasarkan domisili yang tercatat pada profil; hanya anggota yang dapat Anda lihat.</p>
 <div class="konsul-grid">{#each data.groups as group}<a class="konsul-card" href={'?'+new URLSearchParams({city:group.key,tab:'members'})}><span class="konsul-icon">⌖</span><strong>{group.label}</strong><span>{group.total} anggota{group.own?' · Konsul Anda':''}</span><small>Lihat anggota →</small></a>{:else}<p>Belum ada Konsul yang cocok.</p>{/each}</div>
 {:else}
 <p><a href="/konsul">‹ Semua Konsul</a></p><nav class="profile-tabs">{#each Object.entries(konsulTabs) as [tab,label]}<a href={href(tab)} aria-current={data.tab===tab?'page':undefined}>{label}</a>{/each}</nav>
 {#if data.tab==='members'}
 {#each data.members as m}<article class="member-row"><MemberPhoto id={m.id} kind="avatar" label={m.name} available={m.avatar}/><div class="member-info"><a href={'/profile/'+m.id}><strong>{m.name}</strong></a><p class="muted small">{[m.city,m.profession,m.cohort_number?'Angkatan '+m.cohort_number:null,m.graduation_year?'Lulus '+m.graduation_year:null].filter(Boolean).join(' · ')}</p></div></article>{:else}<p class="muted">Tidak ada anggota yang dapat ditampilkan.</p>{/each}
 {:else}
 <p class="muted small">Postingan anggota Konsul yang dapat Anda lihat. {data.tab==='agenda'?'Agenda berdasarkan kata kunci kegiatan dalam postingan.':''} Konsul bukan audiens publikasi baru.</p>
 {#each data.posts as post}<article class="admin-row"><a href={'/profile/'+post.authorId}><strong>{post.author}</strong></a><p class="small muted">{post.created_at.slice(0,10)}</p>{#if post.body.startsWith(promotionPrefix)}<PromotionCard info={parsePromotion(post.body)} id={post.id} body={post.body} photo={post.photo_attached} manual={data.mediaMode>=4}/>{:else}<p class="post-body">{post.is_repost?'Memposting ulang':post.body}</p>{#if post.photo_attached}<PrivatePhoto id={post.id} manual={data.mediaMode>=4}/>{/if}{/if}<a href={'/app/post/'+post.id}>Buka postingan</a></article>{:else}<p class="muted">Belum ada postingan pada bagian ini.</p>{/each}
 {#if data.next}<a class="secondary compact" href={data.next}>Postingan lebih lama</a>{/if}
 {/if}
 {/if}
 <nav class="page-links">{#if data.page>0}<a href={pageLink(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a href={pageLink(data.page+1)}>Berikutnya</a>{/if}</nav>
</main>
