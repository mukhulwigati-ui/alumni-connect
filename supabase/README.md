# Supabase

Migrasi di direktori ini mencakup keanggotaan FAM, kebijakan RLS, admin, konten dan aktivitas komunitas. Pakai proyek staging atau database terisolasi untuk pengembangan. Hanya URL dan publishable key yang dipakai klien Android atau web.

```sh
supabase/tests/run-postgres.sh
```

Pengujian memakai PostgreSQL 17 terisolasi dengan akun sintetis. Bootstrap meniru peran dan fungsi Supabase yang dipakai migrasi, termasuk antrean `pg_net`. Pengiriman melalui Cloudflare dan Firebase diverifikasi terpisah pada perangkat staging.

Lihat [panduan rilis](../docs/release.md) untuk meninjau riwayat migrasi dan memverifikasi produksi.
