# Rilis produksi ALUMNI CONNECT

## Verifikasi rilis

- Periksa hasil **Development Flutter checks** dan **Build Android APK** untuk revisi yang akan dirilis. Simpan tautan run, artefak APK, dan SHA commit.
- Di staging, gunakan dua alumni sintetis yang telah disetujui. Instal APK pada Android 13 atau yang lebih baru, izinkan notifikasi, dan siapkan PIN layar. Kunci perangkat penerima. Dari akun lain, kirim satu komentar dan satu mention. Periksa munculnya notifikasi FAM secara privat, buka masing-masing notifikasi, dan periksa tab Notifikasi. Ulangi saat aplikasi penerima telah dipindah ke latar belakang. Periksa bahwa mute menahan notifikasi dari pengirim tersebut.
- Periksa masa berlaku signed URL avatar dan akses metadata media R2 dengan peran anggota dan nonanggota. API publik hanya menerima publishable key. Secret FCM dan webhook berada pada Cloudflare dan Vault.

## Pemeriksaan Supabase dan cutover

Skema produksi menggunakan Supabase PostgreSQL 17. Sejumlah migrasi lama sudah dijalankan melalui Dashboard dan versi yang tercatat berbeda dari nama file Git. Cocokkan struktur dan riwayat produksi sebelum menerapkan migrasi baru. Migrasi fitur dimulai dari `20261212034144_reposts.sql`. Simpan cadangan database dan terapkan migrasi yang telah diverifikasi pada salinan staging dalam urutan versi.

```sh
python3 tool/bundle_release_migrations.py > community-release.sql
```

Bundel memuat migrasi setelah baseline dalam satu transaksi. Tinjau SQL, cocokkan versi yang sudah diterapkan, lalu jalankan bundel yang sama pada staging sebelum menerapkannya ke produksi. Catat versi file yang diterapkan dalam riwayat deployment. Uji kembali membership, admin, inbox, dan daftar feed segera setelah transaksi selesai.

Audit awal menemukan fungsi bisnis di skema publik yang menggunakan `SECURITY DEFINER`. Migrasi akses memindahkan implementasinya ke `fam_private` dan mempertahankan tanda tangan REST melalui wrapper. Supabase juga melaporkan pengaturan perlindungan kata sandi bocor yang belum aktif dan fungsi sistem `rls_auto_enable` yang dapat dieksekusi oleh peran klien. Periksa pengaturan Auth dan kebijakan fungsi yang dikelola platform pada proyek produksi.

Setelah commit lolos pemeriksaan dan dibaurkan ke `main`, jalankan sekali **Publish production web** untuk SHA tersebut dengan hasil pemeriksaan database dan perangkat sudah dicatat. Uji halaman dari URL GitHub Pages dan gunakan artefak APK dari revisi rilis yang sama. Worker Cloudflare dan penyimpanan R2 berjalan pada konfigurasi yang sudah ada.
