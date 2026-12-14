# Rilis produksi ALUMNI CONNECT

## Verifikasi rilis

- Periksa hasil **Development Flutter checks** dan **Build Android APK** untuk revisi yang akan dirilis. Simpan tautan run, artefak APK, dan SHA commit.
- Untuk APK distribusi, jalankan **Build Android APK** pada `main` dengan `signed_release` dan version code yang lebih tinggi dari versi terpasang. Masukkan keystore distribusi lama ke secret repositori `FAM_ANDROID_KEYSTORE_BASE64` dan konfigurasikan `FAM_ANDROID_STORE_PASSWORD`, `FAM_ANDROID_KEY_ALIAS`, serta `FAM_ANDROID_KEY_PASSWORD`. Isi variabel `FAM_ANDROID_CERT_SHA256` dari sertifikat APK yang telah dipasang pengguna. Workflow memeriksa sertifikat, application ID dan version code sebelum membuat artefak `alumni-connect-fam-signed-release`. Uji pembaruan dari APK lama dengan akun sintetis sebelum menambahkan APK sebagai aset rilis GitHub.
- Periksa telemetry dan retensi dengan [FAM Zero Bill Guard](zero-bill-guard.md). Terapkan dan uji Worker serta migrasi kuota dan retensi pada staging. Verifikasi bahwa mode reset dan fail-safe berlaku sebelum merilis.
- Di staging, gunakan dua alumni sintetis yang telah disetujui. Instal APK pada Android 13 atau yang lebih baru, izinkan notifikasi, dan siapkan PIN layar. Kunci perangkat penerima. Dari akun lain, kirim satu komentar dan satu mention. Periksa munculnya notifikasi FAM secara privat, buka masing-masing notifikasi, dan periksa tab Notifikasi. Ulangi saat aplikasi penerima telah dipindah ke latar belakang. Periksa bahwa mute menahan notifikasi dari pengirim tersebut.
- Periksa signed URL avatar, lalu jalankan uji unggah dan unduh di lingkungan R2 staging dengan peran anggota dan nonanggota. Ikuti [prosedur uji foto](media-storage.md). API publik hanya menerima publishable key. Secret FCM dan webhook berada pada Cloudflare dan Vault.

## Pemeriksaan Supabase dan cutover

Skema produksi menggunakan Supabase PostgreSQL 17. Sejumlah migrasi lama sudah dijalankan melalui Dashboard dan versi yang tercatat berbeda dari nama file Git. Cocokkan struktur dan riwayat produksi sebelum menerapkan migrasi baru. Migrasi fitur dimulai dari `20261212034144_reposts.sql`. Simpan cadangan database dan terapkan migrasi yang telah diverifikasi pada salinan staging dalam urutan versi.

```sh
python3 tool/bundle_release_migrations.py > community-release.sql
```

Bundel memuat migrasi setelah baseline dalam satu transaksi. Tinjau SQL, cocokkan versi yang sudah diterapkan, lalu jalankan bundel yang sama pada staging sebelum menerapkannya ke produksi. Catat versi file yang diterapkan dalam riwayat deployment. Uji kembali membership, admin, inbox, dan daftar feed segera setelah transaksi selesai.

Smart Timeline memakai `20261214040123_fam_comment_submission_ids.sql` untuk mengulang pengiriman balasan menggunakan UUID yang sama. Terapkan migrasi sebelum publikasi klien dan verifikasi bahwa peran `authenticated` dapat mengirim UUID balasannya tanpa mendapat izin menentukan penulis. Untuk rollback, pulihkan web sebelumnya lalu cabut grant dengan `revoke insert (id) on public.post_comments from authenticated;`. Balasan yang sudah tersimpan tetap tersedia.

Audit awal menemukan fungsi bisnis di skema publik yang menggunakan `SECURITY DEFINER`. Migrasi akses memindahkan implementasinya ke `fam_private` dan mempertahankan tanda tangan REST melalui wrapper. Supabase juga melaporkan pengaturan perlindungan kata sandi bocor yang belum aktif dan fungsi sistem `rls_auto_enable` yang dapat dieksekusi oleh peran klien. Periksa pengaturan Auth dan kebijakan fungsi yang dikelola platform pada proyek produksi.

Setelah commit lolos pemeriksaan dan dibaurkan ke `main`, jalankan sekali **Publish production web** untuk SHA tersebut dengan hasil pemeriksaan database dan perangkat sudah dicatat. Uji halaman dari URL GitHub Pages dan gunakan artefak APK dari revisi rilis yang sama. Sertakan paket Worker hasil perakitan di cutover yang sama. Pertahankan binding dan kredensial FCM yang aktif, lalu arahkan variabel repositori MEDIA_API_URL ke URL Worker media yang sudah diverifikasi.

### Verifikasi Cloudflare staging

Workflow **Verify FAM Cloudflare staging** memakai `CLOUDFLARE_ACCOUNT_ID`,
`CLOUDFLARE_STAGING_API_TOKEN`, dan `FAM_STAGING_DATABASE_URL`. Gunakan token
Workers Scripts Edit dan R2 Storage Edit yang dibatasi ke akun staging.
`FAM_STAGING_DATABASE_URL` harus merupakan URI Postgres untuk proyek Supabase
`gviscddnnosycpolsyvl` dengan direct connection atau session pooler.
`FAM_CF_ANALYTICS_TOKEN` memerlukan Account Analytics Read. Jika tidak diisi,
kolektor mencoba token Cloudflare staging yang sama.

Workflow memeriksa bahwa bucket staging privat, menyiapkan pasangan secret Vault
dan Worker, lalu mengunci operasi cleanup ke dry-run. Pengujian memakai satu
postingan akun sintetis dan satu objek fixture tetap. Build lulus setelah
Supabase mencatat hasil preview bertanda tangan, postingan dan objek tetap
tersedia, serta empat observasi Cloudflare dikirim ke staging. Workflow ini juga
memeriksa apakah input signing tersedia di runner tanpa menampilkan nilainya.

### APK distribusi

Signing memerlukan `FAM_ANDROID_KEYSTORE_BASE64`, `FAM_ANDROID_STORE_PASSWORD`,
`FAM_ANDROID_KEY_ALIAS` dan `FAM_ANDROID_KEY_PASSWORD` di GitHub Actions Secrets.
Simpan fingerprint sertifikat dari APK yang benar-benar digunakan pengguna pada
variabel `FAM_ANDROID_CERT_SHA256`. APK CI lama diperiksa dengan apksigner dan
dapat memiliki fingerprint Android Debug yang berbeda antar-run. Satu keystore
hanya dapat memperbarui APK dengan sertifikat yang kompatibel.

Jalankan **Build Android APK** dengan `signed_release` pada `main`, memakai
Flutter build number yang lebih tinggi daripada build terpasang. Flutter
menambahkan offset ABI ke versionCode setiap APK split. Setelah verifikasi
sertifikat, package, versionCode, dan smoke test emulator lulus, unduh artefak
kandidat bertanda tangan dan uji APK tersebut pada HP fisik terkunci. Dari akun
alumni lain, kirim balasan dan mention, lalu konfirmasi notifikasi muncul
sebelum layar dibuka dan ketuk notifikasi untuk memeriksa tab Notifikasi.

Setelah lulus, jalankan ulang workflow tanpa `signed_release`, isi
`publish_candidate_run` dengan ID run kandidat tersebut, lalu aktifkan
`physical_fcm_verified`. Workflow memverifikasi commit, fingerprint, dan
SHA-256 kandidat sebelum menerbitkan APK yang sama dan memeriksa unduhan publik.
Rilis berikutnya harus memakai fingerprint rilis sebelumnya dan nomor build yang
lebih tinggi. Simpan salinan keystore distribusi secara privat agar pembaruan
berikutnya bisa dipasang di atas versi sebelumnya.

### Provisioning quota produksi

Setelah staging lulus dan migrasi kuota produksi diterapkan, jalankan
**Deploy FAM media quota guard** pada `main` untuk SHA rilis yang tepat.
Gunakan `FAM_PRODUCTION_DATABASE_URL` dari Session pooler proyek produksi
`wkcqdolvkggokbpiyelc`, `FAM_QUOTA_INGEST_SECRET` dengan minimal 32 karakter
acak, dan `FAM_CF_ANALYTICS_TOKEN` dengan izin Analytics Read. Ketiganya
disimpan sebagai GitHub Actions Secrets. Token Cloudflare produksi dan Account
ID tetap menggunakan pengaturan repository yang sudah ada.

Workflow memasangkan Vault dan Worker, memeriksa bahwa empat observasi
Cloudflare tersimpan serta mode kuota mengizinkan media, lalu mengganti
modul media dengan binding FCM tetap terjaga. Cleanup produksi berjalan
dalam mode dry-run. **FAM quota observations** memakai kunci ingest yang sama
untuk pengukuran terjadwal. Jalankan **Publish production web** setelah
endpoint Worker produksi mengembalikan `quota_guard: 2` dan
`upload_enabled: true`.
