# ALUMNI CONNECT

**Terhubung Tanpa Batas** — prototipe Android berbasis Flutter, dalam Bahasa Indonesia.

> [!WARNING]
> Ini adalah prototipe **offline/lokal**. Tidak ada akun online, server, verifikasi keanggotaan, atau isolasi data alumni antar sekolah. **Jangan masukkan data alumni sungguhan atau data pribadi sensitif.**

## Fitur prototipe 0.1
- Beranda dan posting status teks
- Like dan komentar lokal
- Profil alumni: nama, sekolah, angkatan, kota, profesi
- Pencarian profil lokal
- Agenda kegiatan lokal
- Penyimpanan data di perangkat menggunakan `shared_preferences`

## Mendapatkan APK Android
1. Buka tab **Actions** repositori.
2. Pilih **Build Android APK** (workflow otomatis berjalan setelah push ke `main`; atau gunakan **Run workflow**).
3. Setelah proses selesai dan berstatus hijau, klik workflow run tersebut.
4. Di bagian **Artifacts**, unduh **alumni-connect-android-debug**.
5. Ekstrak ZIP unduhan untuk mendapatkan `app-debug.apk`, kemudian instal ke Android.

APK ini adalah **debug build** untuk uji coba; belum cocok untuk publikasi di Google Play Store.

## Pengembangan lokal
```sh
flutter create --platforms=android --org id.alumniconnect --project-name alumni_connect .
flutter pub get
flutter analyze lib
flutter build apk --debug
```

## Rencana produksi
Supabase Auth, organisasi multi-sekolah dan membership diverifikasi, Row Level Security (RLS), kebijakan privasi & consent, penyimpanan privat, moderasi, chat, notifikasi dan ekspor data admin.

Source code belum diuji dengan Flutter SDK lokal; status build dapat dilihat melalui GitHub Actions.
