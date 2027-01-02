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

### Font web yang tidak dipakai

Pada rilis `df8f76c`, seluruh referensi ikon Font Awesome di kode aplikasi
adalah ikon merek (WhatsApp, Telegram, Facebook, dan X). Artefak Dart JS tidak
memuat keluarga `FontAwesomeRegular` atau `FontAwesomeSolid`, namun mesin
Flutter mengunduh keduanya dari manifest font (27,5 KB + 175,9 KB pada audit
mobile, sekitar 203 KB transfer). Langkah persiapan rilis boleh menghapus hanya
dua deklarasi ini dari manifest web bila nama keluarga, aset, bobot, dan hasil
pemeriksaan kode kompilasi sesuai; font MaterialIcons, Brands, deklarasi lain,
dan semua berkas font asli tetap dipertahankan. Android tidak berubah.

Checksum manifest ringkas ikut diverifikasi setelah rilis. Jika kompilasi
Dart JS berikutnya menggunakan keluarga yang dibuang (termasuk part JS
tertunda), persiapan rilis dihentikan. Pulihkan manifest lengkap melalui rilis
sebelumnya yang belum menggunakan keluarga tersebut, beri waktu cache browser
untuk habis (header max-age saat ini 600 detik), lalu baru ubah guard dan rilis
ikon baru. Migrasi compiler/format Wasm juga memerlukan pemulihan lebih dulu;
format yang tidak dikenal tidak dipangkas.
