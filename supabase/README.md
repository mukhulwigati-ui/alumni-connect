# Supabase setup (development)

Create a Supabase project, then run `migrations/001_alumni_foundation.sql` once in SQL Editor. Enable email authentication. Create test schools and approve test memberships using the dashboard as project administrator. Client users cannot approve themselves. Use synthetic data only until access policies are tested. The Android app is not connected yet. Never commit service-role keys or database passwords. For the Android integration use only the project URL and publishable key. Admin UI, moderation, comments, chat and storage policies are future work.
