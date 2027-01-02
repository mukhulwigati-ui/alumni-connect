# Visibilitas pencarian FAMEDIA

Target halaman publik: `https://famedia.web.id/` (aplikasi) dan
`https://famedia.web.id/tentang/` (informasi komunitas, fitur, dan cara bergabung).
Halaman informasi merupakan HTML asli yang sama untuk pengunjung dan crawler,
dapat dibaca tanpa JavaScript, dan tidak memuat data anggota.

## Rilis pertama halaman Tentang

Sitemap publik dinamis disajikan Worker media dan hanya memasukkan postingan
yang masih diizinkan publik. URL tetap yang diizinkan adalah beranda dan
halaman Tentang. Jangan menambahkan direktori, profil anggota, halaman
aktivasi, Inbox, atau postingan privat ke sitemap.

1. Gabungkan hanya commit yang telah lulus CI. Jalankan **Publish production web**
   pada `main` dengan SHA rilis persis, `smart_sharing=false`,
   `allow_pending_about_sitemap=true`. Verifikasi halaman Tentang 200, canonical,
   konten, metadata sosial, dan CSS; backend Worker lama boleh belum memuat
   URL baru di sitemap pada langkah satu ini.
2. Setelah `/tentang/` benar-benar tersedia, jalankan workflow pada SHA yang sama
   dengan `smart_sharing=true`, `allow_pending_about_sitemap=false`. Worker
   mempertahankan pemeriksaan visibilitas, dan verifier kini wajib menemukan
   halaman Tentang di sitemap. Jangan ulangi pengecualian setelah transisi.
3. Jalankan pemeriksaan URL di Google Search Console untuk halaman beranda dan
   Tentang, lalu ajukan pengindeksan dan kirim ulang `sitemap.xml`. Periksa
   hasil pencarian, tayangan/click/impressions, posisi rata-rata, serta status
   pengindeksan dari waktu ke waktu. Jangan menganggap permintaan pengindeksan
   menjamin indeks atau posisi tertentu.

## Prinsip

Gunakan judul/deskripsi yang benar, konten yang membantu alumni, tautan HTML
yang dapat diikuti dan informasi merek yang konsisten. Jangan membuat halaman
palsu untuk kota, angkatan, atau nama orang, menyembunyikan kata kunci, atau
membuka data yang seharusnya khusus anggota. Halaman aplikasi tetap langsung
menampilkan alur login/aplikasi seperti sebelumnya; informasi HTML di beranda
hanya menjadi fallback nyata jika JavaScript tidak aktif.

Referensi Google Search Central:
- [Search Essentials](https://developers.google.com/search/docs/essentials)
- [JavaScript SEO](https://developers.google.com/search/docs/crawling-indexing/javascript/javascript-seo-basics)
- [Tautan yang dapat di-crawl](https://developers.google.com/search/docs/crawling-indexing/links-crawlable)
- [Nama situs](https://developers.google.com/search/docs/appearance/site-names)
- [Structured data Organization](https://developers.google.com/search/docs/appearance/structured-data/organization)

## Kecepatan mulai aplikasi web

Beranda tetap membuka aplikasi Flutter tanpa klik tambahan atau pengalihan.
Selama mesin aplikasi dan kode sedang dimuat, HTML menampilkan merek dan
status pembukaan yang ringan. Status dilepas pada peristiwa
`flutter-first-frame` dari mesin Flutter yang dipakai rilis saat ini
(3.35.7). Hanya beranda publik yang mendapat status ini; HTML fallback privat
tidak berubah akibat langkah SEO tersebut. Jika pembukaan melewati 15 detik,
teks memberi saran memuat ulang secara manual, tanpa mengubah tautan atau
menghapus sesi.

Logo UI transparan telah diperkecil menjadi 320 px dari master 1536 px
(untuk tampilan hingga 76 logical px); master dan kartu sosial tetap
dipertahankan. Unduhan kode aplikasi menggunakan preload dari fingerprint
rilis yang benar, bukan nama file lama.

Dalam audit kinerja, catat LCP HTML **dan** waktu `fam_flutter_first_frame`
dari Navigation Start secara terpisah. LCP layar pembukaan bukan ukuran
kesiapan aplikasi, autentikasi, maupun jaringan anggota. Jangan menunda
Flutter, menonaktifkan gambar, atau mengubah akses anggota agar skor
Lighthouse/GTmetrix tampak lebih baik.

### Eksperimen renderer WebAssembly (belum untuk produksi)

Migrasi dua adapter browser (encoder gambar WebP dan iframe YouTube
privacy-enhanced) dari dart:html ke package:web 1.1.1 dan dart:js_interop
menggunakan versi package yang sebelumnya sudah dikunci. Resolusi, batas
ukuran, kualitas, bentuk foto, URL iframe yang diizinkan, dan fallback format
lama tetap sama. Tidak mengubah adapter Android.

Workflow eksperimen membangun dart2js dan dual-target Wasm dari kode yang sama,
menggunakan versi Flutter yang sama dan server loopback, tanpa mengakses sesi
atau anggota produksi. Pengujian Chrome --wasm menjalankan codec foto sintetis,
validasi URL dan fixture autentikasi. Browser memeriksa jalur Wasm yang benar
(kegagalan beralih ke fallback tidak dihitung sebagai uji Wasm), lalu menguji
fallback CanvasKit secara eksplisit. Dua pengukuran mobile dingin per renderer
mencatat waktu frame Flutter sebenarnya, Lighthouse (LCP status pembukaan
terpisah dari frame Flutter), TBT dan transfer. Ini belum pengujian CDN
produksi atau dukungan semua browser. Perubahan renderer produksi memerlukan
validasi plugin, browser fallback, dan mekanisme fingerprint/cache rilis
Wasm sendiri; tidak mengubah header COOP/COEP atau menonaktifkan fitur.

### Kandidat penerapan dua target, belum disetujui untuk produksi

Kompilasi eksperimen #116 membuktikan 39 uji Chrome Wasm lulus, termasuk
encoding/decoding foto sintetis 1440×1080, feed, akses anggota dan administrator,
Inbox privat, logout, serta tautan aktivasi. Render pertama yang benar di
jaringan lambat lab turun 31,67 → 27,32 detik (13,8%); TBT Lighthouse
701,5 → 183 ms (73,9%). Skor Wasm tidak tersedia karena Chrome tidak
mengambil tangkapan layar Speed Index, bukan skor A yang sah.

Kandidat penerapan menyimpan JS fallback, Wasm dan modul MJS bersama dalam
direktori berbasis fingerprint isi, mempertahankan nama asli compiler,
manifest font lengkap untuk Wasm dan maksimal dua snapshot lama publik.
Tidak mem-preload salah satu target dalam rilis ganda; loader Flutter
memilih renderer yang sesuai browser. Verifier memeriksa SHA-256, ukuran
artefak, MIME application/wasm serta MIME JavaScript modul. Tidak mengubah
COOP/COEP, browser session, data alumni, Android maupun Alpha. Input
`dual_target` pada workflow deploy tetap false secara default dan hanya dapat
dipakai jika rilis tersebut secara eksplisit telah disetujui. Rollback juga
memakai workflow dengan retensi, tidak menggunakan workflow lama.

Gate baru (belum dijalankan): build JS dari commit produksi df8f76c dan build
dual-target dari kandidat dengan konfigurasi sintetik yang sama, retensi
snapshot publik lama, server lokal gzip/Brotli dengan MIME dan Content-Encoding
sebenarnya, dua pengukuran mobile dingin per encoding/renderer, frame nyata
desktop, Lighthouse yang menyimpan skor null bila metrik tidak sah, sesi
anggota disetujui sintetis untuk cold/warm Inbox, fallback CanvasKit eksplisit,
dan tab versi N−1 terbuka ketika direktori terlayani diganti. Seluruh tes
otorisasi/admin/privasi dan media Chrome JS/Wasm harus tetap lulus. Uji
browser/perangkat lain dan pemeriksaan staging/rollback masih wajib sebelum
publikasi apa pun; tidak ada Grade A yang dijamin.
