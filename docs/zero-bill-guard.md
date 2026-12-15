# FAM Zero Bill Guard

## Batas yang diperiksa pada 13 Desember 2026

| Layanan | Batas gratis penyedia | Batas operasional FAM |
| --- | --- | --- |
| Database Supabase Free | 500 MB per proyek | 400 MB, hasil `pg_database_size` |
| Storage Supabase Free | 1 GB | 800 MB, estimasi dari ukuran objek di proyek ini |
| Egress Supabase Free | 5 GB tanpa cache dan 5 GB dari cache per siklus tagihan organisasi | 4 GB masing-masing |
| Cloudflare R2 Standard | 10 GB-bulan, 1 juta operasi Kelas A, 10 juta Kelas B per bulan | 8 GB kapasitas terukur, 800 ribu Kelas A, 8 juta Kelas B |
| Cloudflare Workers Free | 100 ribu permintaan per hari per akun, reset pukul 00.00 UTC | 80 ribu per hari sebagai ambang aplikasi |
| GitHub Actions | Runner standar repositori publik gratis. Penyimpanan dan runner yang lebih besar mengikuti aturan akun | Pemantauan cache dan artefak terpisah. Menit dari API penagihan bila tersedia |
| Firebase Cloud Messaging | FCM tersedia tanpa biaya. Kuota bawaan HTTP v1 umumnya 600 ribu pesan per menit per proyek, dengan batas tambahan per perangkat | Pemantauan kuota proyek membutuhkan akses Cloud Monitoring. Dashboard menampilkan belum tersedia sampai ada observasi |

Sumber resmi proyek dan organisasi. [Supabase](https://supabase.com/pricing) · [Egress Supabase](https://supabase.com/docs/guides/platform/manage-your-usage/egress) · [R2](https://developers.cloudflare.com/r2/pricing/) · [Workers](https://developers.cloudflare.com/workers/platform/limits/) · [GitHub Actions](https://docs.github.com/en/billing/concepts/product-billing/github-actions) · [Firebase](https://firebase.google.com/docs/cloud-messaging/throttling-and-quotas)

## Data dan pembatasan

- Admin FAM melihat sumber, pemakaian, sisa, persentase, waktu pengukuran, reset dan indikator kedaluwarsa. Pengukuran database dan estimasi objek Storage dijadwalkan setiap 15 menit. Storage yang tidak memiliki metadata ukuran lengkap dibiarkan kedaluwarsa.
- Workflow **FAM quota observations** menjalankan `tool/collect_quota.py` setiap 15 menit (jadwal GitHub dapat tertunda). Cloudflare Analytics menyediakan hitungan Workers dan snapshot Storage R2. Kelas A dan B dihitung dari hasil R2 Analytics, dengan aksi berkategori tidak dikenal dihitung pada kedua kelas. Angka kapasitas byte R2 berbeda dari GB-bulan pada invoice. GitHub menyediakan ukuran cache. Jumlah ukuran artefak adalah estimasi dan daftar billing GitHub bersifat opsional.
- Siapkan token Cloudflare dengan hak baca Analytics, ID akun Cloudflare, URL dan publishable key Supabase lewat opsi workflow. Daftarkan satu kunci acak khusus ingest dengan nama Vault `fam_quota_ingest_secret` dan secret GitHub `FAM_QUOTA_INGEST_SECRET`. Opsional, isi `FAM_GITHUB_BILLING_TOKEN` dengan kredensial yang bisa membaca billing akun. Workflow meninggalkan data lama agar indikator kedaluwarsa tetap terlihat jika akses penyedia gagal.
- Egress Supabase mengikuti siklus organisasi. Dokumentasi menggunakan laporan Usage di Dashboard dan log API Gateway yang belum memiliki byte respons. FCM membutuhkan akses metrik proyek Google. Keduanya dapat menerima pengukuran bertanda tangan dari kolektor pemilik melalui kontrak di `tool/collect_quota.py`. Selama belum ada sumber, nilainya kosong (ditampilkan sebagai belum terukur, bukan 0%) dan mode minimal 1 berlaku: polling diperlambat, foto tetap dimuat otomatis. Aplikasi menghentikan pemuatan foto otomatis bila mode komunitas atau mode baca media mencapai 2. Informasi teknis kuota hanya tampil di dashboard Admin FAM. Egress yang sudah pernah terukur memicu mode 4 jika menjadi kedaluwarsa.
- Mode 1–4 mulai pada 50%, 75%, 85%, dan 95%. Penurunan memerlukan ruang tambahan tiga poin persentase. Database, Storage, dan kapasitas R2 tidak direset setiap bulan. Mode 4 membatasi feed langsung melalui RLS dan menyediakan tampilan kuota khusus admin yang haknya diverifikasi lagi di database.
- Worker memerlukan `MEDIA_QUOTA_SECRET` yang cocok dengan Vault `fam_r2_quota_secret`. Tanpa secret atau observasi Cloudflare yang segar, permintaan foto gagal tertutup. Reservasi transaksi mencatat kemungkinan satu PUT dan satu HEAD per unggahan, atau satu GET per unduhan. Database mencatat estimasi konservatif terpisah dari pengukuran penyedia. Konfigurasi manual Worker tetap tersedia. Jalur FCM lama tetap lewat modul yang sama.
- Batas akun tetap berlaku untuk proyek atau aplikasi lain pada akun yang sama. Permintaan yang ditolak oleh aplikasi sudah dapat dihitung oleh Workers. Kredensial R2 langsung, binding Worker lain dan endpoint penyedia berada di luar reservasi aplikasi. Pantau lonjakan, keterlambatan Analytics, kelas penyimpanan R2, dan biaya Cloudflare melalui dashboard akun. Gunakan kelas R2 Standard. Target Rp0 bergantung pada penggunaan akun dan konfigurasi penyedia.

Pembatasan manual media hanya tersedia untuk admin FAM yang disetujui. Admin memilih tingkat pembatasan dan mengisi alasan. Pembatasan berakhir otomatis setelah dua jam atau dapat diakhiri lewat opsi **Ikuti pengukuran otomatis**. Server tetap mengambil tingkat tertinggi antara pembatasan manual dan proteksi dari metrik yang diukur. Pendaftaran, agenda, dan linimasa tetap mengikuti mode komunitas. Setiap perubahan tercatat di audit privat dengan pelaku, alasan, mode lama, mode baru, dan waktu kedaluwarsa.

## Retensi dan dry-run

1. Pastikan Data API hanya mengekspos skema yang diperlukan. Jalankan `supabase/tests/run-postgres.sh`, `supabase/tests/run-postgrest.sh --media` dan `node --test cloudflare/cleanup.test.mjs test/push_payload_test.mjs`.
2. Pasang Worker di lingkungan staging dengan bucket privat. Letakkan URL endpoint Worker di Vault `fam_r2_cleanup_url` dan kunci terpisah di Vault `fam_r2_cleanup_secret` serta secret Worker `MEDIA_CLEANUP_SECRET`. Mode awal adalah `dry-run`. Biarkan `MEDIA_CLEANUP_DELETE` kosong.
3. Gunakan postingan dan gambar sintetis. Pindai kandidat lewat `fam_private.scan_r2_retention()`, lalu panggil `fam_private.dispatch_r2_cleanup()`. Jalankan ulang dispatcher setelah pg_net merespons, lalu cocokkan status `preview` dan jumlah kandidat pada `fam_private.r2_cleanup_batches`. Periksa bahwa foto dan postingan tetap ada.
4. Hanya setelah dry-run berhasil, aktifkan `MEDIA_CLEANUP_DELETE=true` dan mode database `live` di staging. Pastikan foto profil, banner, post yang masih dalam masa simpan, dan post dengan laporan terbuka tetap ada. Uji sengaja pada data sintetis sebelum produksi. Kembalikan mode ke `dry-run` saat memeriksa insiden.
5. Kandidat retensi bergambar harus berumur 30 hari untuk postingan reguler atau 60 hari untuk UMKM dan menunggu satu hari setelah pemindaian. Pemeriksaan ulang dilakukan di bawah row lock sebelum menghapus baris. Post dengan lampiran lama pada tabel produksi `public.post_media` dipertahankan karena kepemilikan bucket lamanya belum dipetakan. Job retensi teks produksi yang tercatat di `ops/production-migrations` tetap menangani post teks.
6. Penghapusan post non-repost membuat antrean persisten dalam transaksi yang sama. Masa tenggang satu jam melindungi unggahan yang terputus. Dispatcher memproses hingga 100 kunci per batch, menunggu status HTTP, dan menjadwalkan ulang kegagalan. Worker hanya menerima kunci `posts/<uuid>/photo`, memverifikasi HMAC dan mengklaim batch satu kali di database. Mode database dan Worker keduanya harus mengizinkan penghapusan.

## Audit pg_net

Pada staging dan produksi, permintaan HTTP anonim dengan profil `net` dan `fam_private` ditolak oleh PostgREST dengan HTTP 406 (`PGRST106`). Pemeriksaan katalog produksi menunjukkan peran SQL `anon` dan `authenticated` masih mewarisi izin pada `net` dari pengaturan platform. Kedua peran tidak memiliki akses ke `vault.decrypted_secrets`. Pertahankan pengaturan skema Data API dan akses SQL Database. Migrasi ini tidak mengubah role sistem Supabase atau webhook push. Pembatasan katalog produksi ini tetap menjadi risiko jika skema internal kemudian diekspos.

## WebP lama

`tool/prepare_legacy_webp.py` menyiapkan maksimal 20 kandidat per batch secara default dari ekspor privat. Masukan JSONL berisi `kind` (`avatar`, `banner`, `post`, atau `umkm`), `source` (jalur lokal), `remote_key`, dan `source_version` (ETag atau versi asli). Instal Pillow di lingkungan skrip. Direktori hasil memuat berkas WebP terverifikasi dan manifest ukuran, versi, dan checksum. Kandidat yang lebih besar, lebih dari target, atau melewati ambang perubahan visual dipertahankan dalam format semula. Tinjau sampel visual sebelum cutover.

Skrip hanya menyiapkan kandidat secara lokal. Saat menerapkan hasil, pertahankan salinan asli dan verifikasi versi objek masih cocok. Cloudflare R2 menyediakan penulisan kondisional berdasarkan ETag. Untuk avatar dan banner pada Supabase Storage, API S3 mendokumentasikan kondisi ETag untuk GET dan HEAD. Kondisi PUT untuk mengganti objek bersama perubahan pengguna belum terverifikasi, sehingga migrasi massal profil/bannernya belum aktif.

Endpoint pengukuran dan klaim batch di skema publik berjalan dengan hak pemanggil. Fungsi yang memeriksa kunci dan menyimpan data ditempatkan di `fam_private`. Migrasi penghubung mempertahankan nama RPC agar kompatibel dengan Worker dan kolektor.


## Backup produksi sebelum cutover

- Atur variabel repositori `FAM_BACKUP_AGE_RECIPIENT` ke kunci publik age yang dimiliki pengelola. Workflow mendukung `age1` dan `age1pq1`. Kunci privat tetap disimpan oleh pengelola. Workflow **Encrypt FAM production database backup** memakai koneksi produksi yang sudah disimpan di GitHub Secrets.
- Workflow memakai transaksi hanya-baca untuk arsip logis skema aplikasi `public`, `auth`, `storage`, dan `fam_private`. Arsip dibaca ulang seluruhnya, kemudian tabel `public.schools` dipulihkan ke instans PostgreSQL sementara tanpa jaringan. Vault, kunci platform, dan isi objek R2 atau Supabase Storage dikelola dan dipulihkan terpisah.
- Unduh artefak terenkripsi dalam delapan hari, jalankan `sha256sum -c SHA256SUMS`, dan simpan ciphertext dalam penyimpanan privat. Uji dekripsi secara lokal dengan `age --decrypt --identity fam-backup-key.txt --output fam-production.dump fam-production.dump.age`, lalu gunakan `pg_restore --list fam-production.dump`. Simpan atau hapus salinan hasil dekripsi di perangkat privat.
- Pastikan pemilik bisa mendekripsi snapshot sebelum mengubah produksi. Verifikasi lokal tabel sampel tidak menggantikan simulasi pemulihan lengkap pada proyek Supabase terpisah.

## Verifikasi akses skema internal

Jalankan pemeriksaan baca-saja dengan publishable key. Pemeriksaan gagal jika
PostgREST tidak menolak profil skema internal dengan `PGRST106`.

```sh
python3 tool/check_supabase_schema_exposure.py staging
python3 tool/check_supabase_schema_exposure.py production
```

Audit katalog pada 14 Desember 2026 menemukan grant SQL bawaan pada `net`
untuk `anon` dan `authenticated`. Tabel antrean dan respons dikelola oleh
`supabase_admin`, dan role `postgres` proyek tidak memiliki grant option yang
diperlukan untuk mencabut izin. Jalur aplikasi yang bergantung pada pg_net
mencakup `public.dispatch_reply_push()` dan
`fam_private.dispatch_r2_cleanup()`. Keduanya dibatasi pada eksekusi internal.

Pertahankan pengecualian `net`, `fam_private`, dan `vault` dari skema Data API.
Tinjau ulang setelah pembaruan ekstensi atau konfigurasi Data API. Perubahan
grant ekstensi harus dilakukan melalui prosedur yang didukung Supabase dan
diverifikasi terhadap push serta cleanup di staging sebelum diterapkan ke
produksi.

## Prakiraan dan kesehatan operasional

Dashboard Admin FAM memproyeksikan hitungan Workers harian dan operasi R2 bulanan secara linear berdasarkan penggunaan yang sudah terukur pada siklus UTC yang diketahui. Minimal satu jam untuk Workers dan dua hari untuk R2; observasi kedaluwarsa, reset yang tidak diketahui, kapasitas, serta egress resmi Supabase yang belum terukur tidak diproyeksikan. Peringatan muncul pada prediksi 75% atau lebih dari batas operasional, termasuk perkiraan waktu habis jika tercapai dalam siklus. Ini bukan tagihan, deteksi anomali otomatis, atau perubahan mode proteksi.

Status retensi R2 hanya memuat agregat: mode, kandidat, antrean, preview terverifikasi, dan hasil batch terakhir. Tidak ada data anggota atau kunci objek. Mode dry-run tetap aman sampai preview kandidat nyata berhasil. Lima RPC Smart Sharing memakai wrapper invoker dan helper privat dengan hak owner; uji publik lama dan numerik memastikan hanya postingan yang sengaja dipublikasikan dapat dibaca. Sinkronisasi status_id mempertahankan ID yang ada pada produksi. Peringatan leaked-password Supabase Auth membutuhkan paket Pro, sehingga tidak diaktifkan untuk target Rp0.

Backup terenkripsi dijadwalkan mingguan pada Minggu 03:23 UTC, hanya apabila pemilik sudah mengatur `FAM_BACKUP_AGE_RECIPIENT` dengan kunci publik miliknya. Artefak ciphertext disimpan delapan hari. Tanpa kunci publik pemilik workflow dilewati, bukan membuat backup tidak terenkripsi. Pemulihan lengkap tetap harus diuji oleh pemegang kunci privat.
