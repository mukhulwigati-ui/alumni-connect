# SOP penanganan privasi, penghapusan akun, dan keselamatan anak

Kontak resmi: aris.suharyanto79@gmail.com. Pantau kotak masuk secara teratur. Target penyelesaian 30 hari kalender setelah identitas terverifikasi, dengan konfirmasi ke pemohon. Jangan menyalin informasi akun ke tiket publik.

## Penghapusan akun
1. Verifikasi kepemilikan akun melalui alamat terdaftar atau proses alternatif yang dapat dipercaya. Jangan meminta password, OTP, token, atau recovery link.
2. Catat lingkup permintaan akun/data. Tinjau kasus per akun. Jangan menjalankan SQL penghapusan global. Jika pemohon admin, alihkan tanggung jawab administratif secara aman sebelum penghapusan.
3. Inventarisasi seluruh data dan objek milik ID akun: profil/membership, avatar/banner di Supabase Storage, postingan/komentar, media dan metadata Cloudflare R2, interaksi, notifikasi, push token, preferensi, laporan/audit, role, serta staging undangan/impor. Periksa relasi, cache dan media orphan di lingkungan uji. Gunakan prosedur admin resmi; menghapus satu baris auth saja tidak cukup.
4. Hentikan undangan dan reaktivasi otomatis. Hapus staging terkait atau pertahankan hanya informasi minimal yang benar-benar perlu dan dibenarkan untuk menghindari pengiriman ulang. Koordinasikan data sumber terpisah dengan pengelola berwenang.
5. Cabut sesi, hapus akun autentikasi, dan hapus data terkait serta media asli dalam kendali FAMEDIA dengan mekanisme admin resmi dan sesuai lingkup terverifikasi. Periksa cache/thumbnail publik. Verifikasi bahwa akun tak dapat login, profil/konten tidak dapat diakses, data/media dan push token terkait tidak lagi digunakan.
6. Jika wajib mempertahankan informasi minimal karena alasan hukum, keamanan atau pencegahan penipuan, catat alasan, batas akses, jadwal retensi dan penghapusan; jika cadangan dipulihkan, terapkan kembali penghapusan. Jangan memperlakukan suspensi sebagai penghapusan.
7. Konfirmasikan hasil dan pengecualian retensi kepada pemohon. Bila ada kendala, beri penjelasan dan estimasi yang diperbarui.

## Laporan keselamatan anak
Pantau laporan postingan/komentar dan email. Jangan meminta pengunggahan ulang materi eksploitasi. Prioritaskan dan batasi akses, hapus konten yang diketahui melanggar, tindak akun pelanggar, dan laporkan materi pelanggaran yang dikonfirmasi ke otoritas sesuai hukum. Batasi akses ke catatan laporan. Tetapkan individu berwenang sebagai kontak keselamatan anak di Play Console.

**Alur permintaan manual:** halaman publik membuka email kepada pengurus. Tidak ada penghapusan otomatis dan tidak ada klaim penyelesaian sebelum hasil diverifikasi per kasus.
