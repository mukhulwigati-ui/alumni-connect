# FAM Smart Sharing

Postingan lama dan baru bersifat **Khusus Anggota FAM** sampai penulis memilih
**Publik**. Promosi berisi nomor WhatsApp, repost, dan kutipan tetap berada di
dalam komunitas. Postingan publik menampilkan teks yang ditulis untuk publik
serta foto yang memang dilampirkan pada postingan itu. Kolom akun, profil,
komentar, balasan, dan hasil polling tidak termasuk dalam pratinjau.

## Validasi dan rilis

1. Di staging, terapkan migrasi Smart Sharing. Jalankan pengujian PostgreSQL,
   PostgREST dan Worker. Uji postingan dengan akun alumni sintetis, lalu ubah
   visibilitas, cabut persetujuan, dan hapus postingan. Setelah tiap perubahan,
   periksa detail, foto, dan sitemap sebagai pengunjung tanpa sesi.
2. Sesudah CI dan staging lulus, merge ke `main`. Pastikan backup produksi
   terenkripsi tersedia dan dapat dipulihkan. Terapkan hanya migrasi Smart
   Sharing yang tertunda di Supabase produksi, setelah backup terverifikasi.
3. Jalankan **Publish production web** sekali pada commit yang sudah diuji,
   dengan `smart_sharing=true`. Gate memastikan migrasi tersedia dan tabel
   `posts` tetap tertutup untuk anon, lalu memperbarui Worker media yang sudah
   dipakai dan membatasi routing baru pada `/post/*`, `/share-media/*`, dan
   `/sitemap.xml`. Token rilis Cloudflare harus punya izin Zone Read, Workers
   Routes Edit pada zona `famedia.web.id`, dan Workers Scripts Edit untuk Worker
   yang ada. Domain harus diproksikan Cloudflare agar route dapat berjalan.
4. Periksa respons HTTP 200 untuk postingan uji publik, HTTP 404 dengan
   `noindex` untuk tautan privat, dan bahwa foto privat tetap ditolak.
   Periksa canonical, Open Graph, Twitter Card, JSON-LD dan sitemap. Periksa
   URL lama `/?post=…` serta `/.well-known/assetlinks.json`. Pengindeksan
   Google dan tampilan ulang pratinjau ditentukan penyedia masing-masing.
5. Build APK bertanda tangan dari commit `main` yang sama. Gunakan nomor build
   yang lebih besar dan gate FCM fisik yang sudah berlaku sebelum publikasi APK.

## Privasi, cache dan biaya

Halaman, foto, serta sitemap tidak disimpan di cache CDN agar perubahan izin
berlaku pada permintaan berikutnya. Mesin pencari dan aplikasi berbagi bisa
menyimpan salinannya sendiri. Sitemap dibatasi ke 1.000 postingan publik terbaru.
Panggilan foto bertanda tangan dan memakai penghitung Class B yang sama dengan
foto komunitas. Mode hemat database dapat menghentikan proyeksi publik, sementara
mode maintenance media menghentikan pembacaan foto. Alur ini tidak menyediakan
layanan baru dan tetap bergantung pada batas kuota gratis yang berlaku.

## Rollback

Gate mencoba mengembalikan modul Worker lama dan hanya menghapus route baru
yang dibuat run itu jika pengecekan Worker gagal. Untuk rollback manual,
nonaktifkan binding `FAM_PUBLIC_SHARING` dan hilangkan tiga route yang
disebutkan di atas jika ingin mengembalikan halaman link lama. Kembalikan
deployment Pages yang sebelumnya lolos. Bila perlu hentikan akses publik
di database dengan mencabut EXECUTE ketiga RPC publik dari `anon` dan
`authenticated`. Pertahankan kolom `is_public` agar pilihan anggota dan
postingan yang sudah ada tidak hilang.
