# ALUMNI CONNECT

Komunitas digital Forum Alumni Al Muttaqin (FAM) untuk alumni yang telah diverifikasi. Beranda mencakup komentar, repost, kutipan, mention, polling, tayangan dan tren hashtag. Alumni bisa menyimpan postingan, mengatur blokir dan mute, serta membaca pengumuman dan agenda FAM. Pengelola FAM meninjau pendaftaran dan laporan dari dashboard admin.

## Pengembangan

Gunakan Flutter 3.35.7 dan Java 17 untuk build Android.

```sh
flutter create --platforms=android,web --org id.alumniconnect --project-name alumni_connect --no-pub .
python3 tool/configure_android.py
flutter pub get --enforce-lockfile
flutter analyze --no-fatal-infos --no-fatal-warnings lib test/community_widgets_test.dart
flutter test --no-pub test/community_widgets_test.dart
flutter test --no-pub --platform chrome test/community_widgets_test.dart
supabase/tests/run-postgres.sh
node --test test/push_payload_test.mjs
flutter build web --release --base-href /alumni-connect/
flutter build apk --release --split-per-abi
```

Flutter dapat menghasilkan `test/widget_test.dart` saat membuat scaffold. Hapus file contoh itu jika dibuat dan belum dilacak Git.

Untuk mengarahkan build ke Supabase staging, gunakan `--dart-define=SUPABASE_URL=...` dan `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`. Untuk Android staging, jalankan `tool/configure_android.py` dengan pengaturan klien Firebase `FIREBASE_APP_ID`, `FIREBASE_API_KEY`, `FIREBASE_SENDER_ID`, dan `FIREBASE_PROJECT_ID`.

## APK dan rilis

Workflow **Build Android APK** mengunggah artefak `alumni-connect-android-release` berisi APK untuk ARM, ARM64, dan x86_64. Pilih build berstatus sukses dari commit yang akan diuji. Artefak CI biasa menggunakan penandatanganan scaffold Flutter. Jalur rilis bertanda tangan menggunakan keystore lama dan memverifikasi sidik jari sertifikat sebelum menghasilkan artefak distribusi.

Workflow **Publish production web** dijalankan secara manual untuk satu commit di `main` setelah pengujian selesai. Prosedur pemeriksaan migrasi dan perangkat ada di [panduan rilis](docs/release.md).

Lihat [FAM Zero Bill Guard](docs/zero-bill-guard.md) untuk metrik biaya, retensi foto dan prosedur dry-run.
