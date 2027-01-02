<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import {canAdmin,isQueue,queueTitles} from '#lib/management.ts';
 let {data,form}=$props();
 const val=(v:unknown)=>v==null?'':String(v);
 const names:Record<string,string>={summary:'Ringkasan',pending:'Pendaftaran baru',approved:'Anggota terverifikasi',recent:'Postingan 7 hari',roles:'Kelola jabatan',alerts:'Notifikasi pendaftaran',resolved:'Laporan postingan yang saya selesaikan (7 hari)',audit:'Audit jabatan',...queueTitles};
 const cards=[['pending','pending'],['approved','approved'],['posts_7d','recent'],['open_reports','posts'],['open_profile_reports','profiles'],['open_message_reports','messages'],['my_resolved_7d','resolved']];
 const roleLabels:Record<string,string>={super_admin:'Super Admin',admin:'Admin',moderator:'Moderator',member:'Anggota'};
</script>
<svelte:head><title>{data.title} | FAMEDIA</title></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/feed">Kembali ke Beranda</a></header>
<main class="admin-shell"><div class="admin-hero"><p>FAM FAALUJA · PENGELOLAAN</p><h1>{data.title}</h1><p>Kelola komunitas dengan aman. Hak akses telah diperiksa oleh server.</p></div>
<nav class="profile-tabs admin-nav"><a href="/admin">Ringkasan</a>{#if canAdmin(data.role)}<a href="?view=pending">Pendaftaran</a><a href="?view=alerts">Notifikasi</a><a href="?view=roles">Jabatan</a><a href="/admin/quota">Kuota</a><a href="/bulletin/announcement">Pengumuman</a><a href="/bulletin/agenda">Agenda Alumni</a>{/if}<a href="?view=posts">Moderasi</a><a href="?view=comments">Komentar</a><a href="?view=profiles">Profil</a><a href="?view=messages">Pesan dilaporkan</a>{#if data.role==='super_admin'}<a href="?view=audit">Audit</a>{/if}</nav>
{#if form?.message}<p class="notice" role="alert">{form.message}</p>{/if}
<h2>{names[data.view]}</h2>
{#if data.view==='summary'}
 {#if data.hasUnreadRegistration}<p class="notice"><a href="?view=alerts">Ada notifikasi pendaftaran baru →</a></p>{/if}
 <p class="muted">Ketuk kartu untuk melihat rincian. Statistik dihitung oleh server.</p>
 <div class="admin-grid">{#each cards as [key,view]}{#if key in data.stats}<a class="admin-card" href={'?view='+view}><span>{names[view]}</span><strong>{data.stats[key]??'—'}</strong><small>Lihat rincian →</small></a>{/if}{/each}</div>
{:else}
 {#if data.view==='messages'}<p class="notice">Hanya bukti pesan yang dilaporkan. Percakapan pribadi lainnya tidak tersedia.</p>{/if}
 {#if isQueue(data.view)}<p class="muted small">Maksimal 30 laporan tertua. Setelah ditangani, laporan berikutnya akan muncul.</p>{/if}
 {#if ['approved','recent'].includes(data.view)}<p class="muted small">Rincian yang dapat dilihat sesuai aturan privasi anggota.</p>{/if}
 {#each data.rows as row}
 <article class="admin-row">
 {#if data.view==='pending'||data.view==='approved'||data.view==='roles'}<strong>{val(row.display_name)}</strong><p class="muted small">{data.view==='roles'?roleLabels[val(row.management_role)]??'Anggota':[row.city,row.profession,row.graduation_year].filter(Boolean).join(' · ')}</p>
  {#if data.view==='approved'}<a href={'/profile/'+val(row.user_id)}>Buka profil</a>{/if}
 {:else if data.view==='alerts'}<strong>Pendaftaran {row.registration_status==='pending'?'menunggu pemeriksaan':'terverifikasi'}</strong><p class="muted">{val(row.created_at)} · {row.read_at?'Dibaca':'Baru'}</p><a href="?view=pending">Tinjau pendaftaran</a>
 {:else if data.view==='audit'}<strong>{roleLabels[val(row.previous_role)]??'—'} → {roleLabels[val(row.new_role)]??'—'}</strong><p>{val(row.reason)}</p><small>{val(row.changed_at)} · Pelaku {val(row.actor_id)} · Target {val(row.target_id)}</small>
 {:else}<p class="post-body">{val(row.body)}</p>{#if row.reason}<p><strong>Alasan:</strong> {val(row.reason)}</p>{/if}{#if data.view==='recent'||data.view==='resolved'}<a href={'/app/post/'+val(data.view==='recent'?row.id:row.post_id)}>Lihat postingan</a>{/if}{/if}
 {#if data.view==='pending'||data.view==='roles'||isQueue(data.view)||data.view==='alerts'&&!row.read_at}
 <form method="POST" action="?/act" class="admin-action">
  <input type="hidden" name="kind" value={data.view}/><input type="hidden" name="id" value={val(row.user_id??row.id)}/>
  {#if data.view==='roles'}<label>Jabatan<select name="decision" value={val(row.management_role)}>{#each data.role==='super_admin'?['member','moderator','admin','super_admin']:['member','moderator'] as role}<option value={role}>{roleLabels[role]}</option>{/each}</select></label><label>Alasan perubahan<input name="reason" required minlength="8" maxlength="240"/></label>{/if}
  <label class="check-label"><input type="checkbox" name="confirm" value="yes" required/> Saya memahami tindakan ini (data uji).</label>
  <div class="admin-buttons">
  {#if data.view==='pending'}<button name="decision" value="approved" disabled={data.quota>=3} class="primary compact">Setujui</button><button name="decision" value="rejected" disabled={data.quota>=3} class="secondary compact">Tolak</button>
  {:else if data.view==='roles'}<button disabled={data.quota>=3} class="primary compact">Simpan jabatan</button>
  {:else if data.view==='alerts'}<button name="decision" value="read" disabled={data.quota>=3} class="secondary compact">Tandai dibaca</button>
  {:else}<button name="decision" value="resolve" disabled={data.quota>=3} class="primary compact">Selesaikan laporan</button>{#if ['posts','comments'].includes(data.view)}<button name="decision" value="remove" disabled={data.quota>=3} class="secondary compact">Hapus konten dilaporkan</button>{/if}{/if}
  </div>
 </form>{/if}
 </article>
 {:else}<p class="notice">Tidak ada data pada bagian ini.</p>{/each}
 <nav class="page-links">{#if data.page>0&&data.view!=='audit'&&!isQueue(data.view)}<a href={'?view='+data.view+'&page='+(data.page-1)}>Sebelumnya</a>{/if}{#if data.more}<a href={data.view==='audit'?'?view=audit&before='+val(data.rows.at(-1)?.id):'?view='+data.view+'&page='+(data.page+1)}>Berikutnya</a>{/if}</nav>
{/if}
</main>
