<script lang="ts">
 import MobileNav from '#lib/MobileNav.svelte';
 import {modeLabel} from '#lib/quota-dashboard.ts';
 let {data,form}=$props();
 const format=(n:number|null,bytes=false)=>n===null?'—':bytes?(n/1000000).toLocaleString('id-ID',{maximumFractionDigits:2})+' MB':n.toLocaleString('id-ID');
 const date=(v:string|null)=>v?new Intl.DateTimeFormat('id-ID',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Jakarta'}).format(new Date(v))+' WIB':'Belum diketahui';
</script>
<svelte:head><title>Pemantauan kuota | FAMEDIA</title></svelte:head>
<MobileNav/>
<header class="topbar"><a href="/feed" class="brand"><img src="/img/fam.png" width="48" height="48" alt="FAM"/> FAMEDIA</a><a href="/admin">Kembali ke pengelolaan</a></header>
<main class="admin-shell"><div class="admin-hero"><p>FAM ZERO BILL GUARD</p><h1>Pemantauan kuota</h1><p>Periksa pemakaian layanan agar komunitas tetap hemat.</p></div>
<div class="admin-grid"><article class="admin-card"><span>Komunitas</span><strong>{modeLabel(data.dashboard.mode)}</strong></article><article class="admin-card"><span>Muat foto</span><strong>{modeLabel(data.dashboard.read)}</strong></article><article class="admin-card"><span>Unggah foto</span><strong>{modeLabel(data.dashboard.write)}</strong></article></div>
{#if data.dashboard.override.expires}<p class="notice">Pembatasan media sementara sampai {date(data.dashboard.override.expires)}.</p>{/if}
{#if data.role==='super_admin'}<details><summary>Atur pembatasan media sementara</summary><form action="?/override" method="POST" class="composer"><p>Hingga 2 jam; pembatasan otomatis tetap berlaku. Jangan menonaktifkan gambar tanpa kebutuhan.</p>
<label>Mode<select name="mode" value={String(data.dashboard.override.mode??0)}><option value="0">Ikuti pengukuran otomatis</option><option value="2">Muat foto secara manual</option><option value="3">Batasi unggah foto</option><option value="4">Jeda layanan foto</option></select></label>
<label>Alasan<input name="reason" required minlength="8" maxlength="240"></label><label class="check-label"><input type="checkbox" name="confirm" value="yes" required> Terapkan pembatasan yang dipilih.</label><button class="primary compact">Terapkan</button></form></details>{/if}
{#if form?.message}<p role="alert" class="notice">{form.message}</p>{/if}
<h2>Penggunaan layanan</h2><div class="admin-grid">{#each data.dashboard.metrics as m (m.id)}
 <article class="admin-card"><span>{m.label}</span><strong>{format(m.used,m.bytes)}</strong><small>Batas: {format(m.limit,m.bytes)}</small>
 {#if m.used===null}<p class="muted">Belum terukur (bukan 0%).</p>{:else if m.stale}<p class="notice">Pengukuran kedaluwarsa.</p>{:else if m.limit!==null&&m.limit>0}<progress max={m.limit} value={Math.min(m.used,m.limit)} aria-label="Penggunaan kuota"></progress><small>{(m.used/m.limit*100).toLocaleString('id-ID',{maximumFractionDigits:1})}% · {modeLabel(m.mode)}</small>{/if}
 {#if m.estimate!==null&&m.used!==null&&m.estimate>m.used}<small>Estimasi batas atas: {format(m.estimate,m.bytes)}</small>{/if}
 {#if m.forecast}<small>Proyeksi hingga reset: {format(m.forecast.projected,m.bytes)}{m.forecast.exceeds?' (berpotensi melampaui batas)':''}. Bukan tagihan aktual.</small>{/if}
 <small>{m.source==='provider'?'Metrik penyedia':m.source==='database'?'Pengukuran database':m.source==='estimate'?'Estimasi':'Sumber belum tersedia'} · Terakhir diperiksa: {date(m.checked)}</small>{#if m.reset}<small>Reset: {date(m.reset)}</small>{/if}</article>
{:else}<p>Belum tersedia pengukuran.</p>{/each}</div>
<section class="admin-row"><h2>Transfer terpantau aplikasi</h2><p class="muted">Estimasi HTTP SDK selama 30 hari, bukan kuota tagihan.</p>
{#if data.dashboard.app.reports!==null&&data.dashboard.app.last}<p>Tanpa cache: {format(data.dashboard.app.uncached,true)} · Cache: {format(data.dashboard.app.cached,true)} · Tidak terklasifikasi: {format(data.dashboard.app.unknown,true)}</p><small>{format(data.dashboard.app.reports)} laporan · {date(data.dashboard.app.last)}</small>{:else}<p>Menunggu laporan pengukuran.</p>{/if}</section>
<section class="admin-row"><h2>Retensi foto R2</h2><p>Status: {data.dashboard.cleanup.mode==='live'?'Aktif':data.dashboard.cleanup.mode==='dry-run'?'Simulasi':data.dashboard.cleanup.mode==='off'?'Nonaktif':'Belum diketahui'}</p><p>Kandidat: {format(data.dashboard.cleanup.candidates)} · Antrean: {format(data.dashboard.cleanup.queued)}</p><small>Verifikasi simulasi: {date(data.dashboard.cleanup.verified)} · Batch terakhir: {date(data.dashboard.cleanup.last)}</small></section>
<p><a href="/admin/quota" data-sveltekit-reload>Muat ulang pengukuran</a></p></main>
