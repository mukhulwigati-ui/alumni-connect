begin;
-- These optional fields inherit membership RLS, including school and block checks.
alter table public.memberships
  add column gender text check (gender in ('male', 'female', 'other')),
  add column whatsapp_number text check (whatsapp_number ~ '^[+][1-9][0-9]{7,14}$');
grant update (gender, whatsapp_number) on public.memberships to authenticated;
notify pgrst, 'reload schema';
commit;
