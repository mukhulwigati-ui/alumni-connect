# Foto postingan FAM

Foto postingan memakai bucket R2 privat lewat Worker. Avatar profil tetap menggunakan Supabase Storage. Aplikasi hanya menampilkan menu **Tambahkan foto** pada postingan milik sendiri ketika build dikonfigurasi dengan `MEDIA_API_URL`.

Worker memeriksa sesi melalui Supabase Auth dan izin postingan melalui PostgREST dengan JWT pemanggil. Aturan RLS yang sama berlaku untuk feed dan unduhan. Akun yang belum diverifikasi, alumni sekolah lain, dan akun yang terkena blokir tidak dapat membaca foto. Unduhan memakai header `Authorization`, respons privat tanpa cache, dan tipe gambar yang dibatasi. Unggahan menerima JPG, PNG, atau WebP nonanimasi hingga 2 MB dengan dimensi maksimal 4096 × 4096. Satu postingan menerima satu foto. Percobaan ulang untuk berkas identik memulihkan penandaan foto jika penyimpanan sudah berhasil dan pembaruan database sempat gagal.

## Uji lokal terisolasi

1. Di checkout, pasang Docker dan gunakan Node.js 22.19 atau lebih baru.
2. Jalankan `npm ci --prefix cloudflare`.
3. Jalankan `supabase/tests/run-postgrest.sh --media`. Skrip membuat PostgreSQL 17 dan PostgREST sementara, menjalankan Workerd dengan bucket R2 lokal, lalu memakai akun dan gambar sintetis. Hasil memeriksa unggah, unduh, kesamaan byte, penolakan akses, batas berkas, dan pemulihan percobaan ulang.
4. Jalankan `supabase/tests/run-postgres.sh` untuk matriks RLS aplikasi dan `node --test test/push_payload_test.mjs` untuk kontrak payload FCM.

## Validasi Cloudflare staging

1. Di Cloudflare, buat bucket privat bernama `fam-media-staging`. Gunakan Worker tersendiri bernama `fam-media-staging` dan hubungkan bucket itu sebagai `MEDIA_BUCKET`.
2. Buat atau pilih Supabase staging. Terapkan bundel migrasi ke staging dan siapkan akun sintetis yang telah disetujui, akun menunggu persetujuan, dan akun sekolah lain. Pada Worker staging, isi `SUPABASE_URL` dan `SUPABASE_PUBLISHABLE_KEY` dengan nilai staging. Atur `MEDIA_ALLOWED_ORIGINS` ke origin web staging. Aktifkan `MEDIA_UPLOADS=true` hanya pada Worker staging.
3. Gunakan `cloudflare/wrangler.media-staging.toml` sebagai referensi build Worker. Untuk build Flutter staging, tetapkan `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, serta `MEDIA_API_URL` dengan `--dart-define`.
4. Masuk sebagai alumni staging, buat postingan teks, lalu buka menu postingan dan pilih **Tambahkan foto**. Unggah foto sintetis kecil. Muat ulang feed dan buka postingan dari akun alumni staging yang kedua. Cocokkan foto yang muncul dengan berkas uji.
5. Coba lagi dari akun menunggu, akun sekolah lain, dan akun yang diblokir. Pastikan foto tidak muncul. Periksa bahwa unggahan kedua dengan berkas berbeda tidak menimpa foto awal.

## Persiapan rilis

Workflow inspeksi mengambil modul Worker aktif secara baca-saja. Perintah `python3 tool/assemble_media_worker.py HEADER_FILE BODY_FILE DIREKTORI_BARU` menghasilkan paket yang membungkus modul lama, termasuk rute FCM, dengan rute foto baru. Simpan paket itu di ruang sementara dengan izin terbatas. Pengaturan Cloudflare yang sudah aktif, termasuk binding rahasia, perlu dipertahankan saat merilis paket bersama aplikasi dan migrasi dalam satu cutover.

## Pratinjau WebP pada bucket produksi

1. Di GitHub **Settings → Environments**, buat environment `r2-webp-preview`.
   Pada **Deployment branches and tags**, pilih **Selected branches and tags**
   dan tambahkan branch `ops/fam-r2-webp-preview`.
2. Tambahkan kedua kredensial S3 sebagai **Environment secrets**. Gunakan
   `FAM_R2_PREVIEW_ACCESS_KEY_ID` untuk Access Key ID dan
   `FAM_R2_PREVIEW_SECRET_ACCESS_KEY` untuk Secret Access Key. Token R2 harus
   memiliki izin **Object Read only** yang terbatas pada bucket `fam-media`.
3. Jalankan **FAM production readiness** pada branch operasional. Workflow
   di `main` tetap memiliki fungsi semula.
   ```sh
   gh workflow run fam-production-readiness.yml --ref ops/fam-r2-webp-preview
   ```

GitHub membaca secret environment saat job dimulai. Job tidak membuat
deployment, hanya membaca metadata dari database dan paling banyak lima objek
dari R2. Hasilnya berupa hitungan tanpa foto atau identitas postingan.
