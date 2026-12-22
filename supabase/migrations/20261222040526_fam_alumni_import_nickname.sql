alter table public.memberships add column if not exists nickname text check (char_length(nickname) <= 80);
grant update (nickname) on public.memberships to authenticated;
create table if not exists public.fam_alumni_import_20261222 (
  source_row integer primary key,
  email text,
  display_name text not null,
  nickname text,
  gender text check (gender in ('male','female','other')),
  cohort_number integer check (cohort_number between 1 and 999),
  state text not null check (state in ('ready','duplicate','review','invalid','existing','created','failed')),
  auth_user_id uuid references auth.users(id) on delete set null,
  error_code text,
  created_at timestamptz not null default now()
);
alter table public.fam_alumni_import_20261222 enable row level security;
revoke all privileges on public.fam_alumni_import_20261222 from public, anon, authenticated;
grant select, insert, update, delete on public.fam_alumni_import_20261222 to service_role;
comment on table public.fam_alumni_import_20261222 is 'Restricted migration staging for the December 2026 alumni import; no client access.';
