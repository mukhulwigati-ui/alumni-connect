# Penutupan akses langsung RPC publik

Migration: `supabase/migrations/20261217170000_fam_worker_only_public_rpc.sql`
Rollback: `ops/rollback/20261217170000_fam_worker_only_public_rpc_rollback.sql`

## Hak akses setelah migration

| RPC | anon | authenticated |
|---|---|---|
| `fam_public_post`, `fam_public_sitemap`, `fam_public_status` | dicabut | dicabut |
| `fam_public_story`, `fam_public_status_sitemap`, `fam_card_jpeg`, `fam_photo_preview_id` | hanya dengan header `x-fam-worker-proof` yang valid | dicabut |
| `fam_reserve_public_photo` | hanya dengan argumen HMAC yang valid (tidak berubah) | dicabut |
| `fam_ingest_quota`, `fam_claim_r2_cleanup` | tidak berubah (sudah HMAC) | tidak berubah |

Proof = `<unix>.<HMAC-SHA256(secret, "fam-public-rpc-v1\\n<fungsi>\\n<argumen>\\n<unix>")>`,
berlaku 60 detik, terikat pada nama fungsi dan argumen. Secret adalah
`MEDIA_QUOTA_SECRET` di Worker = `fam_r2_quota_secret` di Vault (sudah ada).

## Urutan wajib

1. **Staging dulu.** Jalankan migration di `gviscddnnosycpolsyvl`, arahkan Worker staging
   yang baru ke sana, lalu pastikan: halaman postingan publik 200, `/sitemap.xml` 200,
   thumbnail 200, dan `curl` langsung ke `/rest/v1/rpc/fam_public_story` memakai
   publishable key dijawab `42501`. Jalankan rollback sekali, lalu pasang lagi.
2. **Produksi: Worker dahulu.** Deploy Worker baru (*Publish production web* dengan
   `smart_sharing` aktif). Fungsi lama mengabaikan header proof, jadi aman.
3. **Produksi: migration sesudahnya.** Membalik urutan 2 dan 3 membuat halaman publik 503.
4. Verifikasi: ulangi pemeriksaan pada langkah 1 terhadap produksi.
5. Jika halaman publik 503: jalankan file rollback. Aman untuk Worker lama maupun baru.

Jangan me-rollback Worker ke versi tanpa proof selama migration masih terpasang;
jalankan rollback SQL lebih dahulu.

## Batas yang masih ada

- Permintaan langsung yang ditolak tetap sampai ke Supabase API (ditolak murah, tanpa
  membaca postingan). Ini menutup pembacaan data tanpa Worker, bukan membuat endpoint hilang.
- Rate limit Worker (90/IP atau /64, 600 total per menit) berlaku per isolate, bukan global.
- Foto postingan privat yang pemiliknya mengaktifkan "Pratinjau foto" tetap dapat dilihat
  lewat tautan (sesuai dialog persetujuan); respons kini `noindex`.
