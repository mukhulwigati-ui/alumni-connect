# Alur aplikasi Android dan web

- Login web pada browser Android mencoba membuka aplikasi lewat intent yang
  dibatasi ke paket resmi. Tidak ada email, password, kode, access token,
  refresh token, atau data akun yang disertakan. Aplikasi menggunakan sesi
  Android sendiri; bila belum masuk, pengguna perlu login di aplikasi.
  Chrome dan browser lain bisa memblokir peluncuran setelah login asinkron,
  sehingga tombol **Buka aplikasi FAMEDIA** tersedia setelah login.
  Bila aplikasi tidak terpasang, fallback tetap pada web, dengan sesi web
  yang sama dan tanpa pengulangan redirect.
- Pendaftaran Android mengirim email konfirmasi dengan redirect
  `https://famedia.web.id/aktivasi/`. Pengguna membuka email pada perangkat
  tempat mendaftar; kode PKCE hanya dapat ditukar menggunakan verifier yang
  disimpan Supabase saat pendaftaran dimulai. Tombol buat/lupa password
  meminta email di aplikasi dan callback membuka formulir password di aplikasi.
- Tautan invite/recovery produksi yang menggunakan fragment token_hash
  tetap didukung di halaman web bila aplikasi tidak terpasang. Di Android
  verifikasi hanya terjadi apabila pengguna mengetuk Lanjutkan di aplikasi.
  Tautan tidak mengganti sesi akun lain secara diam-diam. Tautan yang membawa
  access_token/refresh_token, origin lain, atau callback yang tidak dikenal
  ditolak. Tidak ada perubahan RLS, status keanggotaan, atau role.
- Sebelum peluncuran kedua platform, pastikan URL callback persis di daftar
  redirect Supabase dan periksa template email signup dan recovery pada
  dashboard (jangan ubah konfirmasi email/SMTP). Pastikan HTTPS
  `/.well-known/assetlinks.json` memuat fingerprint **Play app-signing
  certificate**, bukan semata upload key, dan App Links terverifikasi pada
  perangkat Android yang menginstal build Play.
- Uji end-to-end dengan akun sintetis di staging: login web Android dengan
  dan tanpa aplikasi, login web desktop, signup dan konfirmasi email dari
  aplikasi (cold serta warm launch), reset password, tautan kedaluwarsa,
  serta tautan saat akun berbeda aktif. Jangan memakai akun alumni produksi
  untuk pengujian. Rilis web dan AAB harus berasal dari commit yang sama.
