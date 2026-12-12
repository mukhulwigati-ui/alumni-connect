begin;
create table public.fam_announcements (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools on delete cascade,
  author_id uuid default auth.uid() references auth.users on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  body text not null check (char_length(btrim(body)) between 1 and 5000),
  created_at timestamptz not null default now()
);
create index fam_announcements_list_idx on public.fam_announcements(school_id, created_at desc, id desc);
alter table public.fam_announcements enable row level security;
revoke all on public.fam_announcements from public, anon, authenticated;
grant select, delete on public.fam_announcements to authenticated;
grant insert (school_id, title, body), update (title, body) on public.fam_announcements to authenticated;
create policy announcements_read on public.fam_announcements for select to authenticated
using (public.is_approved_member(school_id));
create policy announcements_publish on public.fam_announcements for insert to authenticated
with check (public.fam_is_admin(school_id) and author_id = (select auth.uid()));
create policy announcements_edit on public.fam_announcements for update to authenticated
using (public.fam_is_admin(school_id)) with check (public.fam_is_admin(school_id));
create policy announcements_remove on public.fam_announcements for delete to authenticated
using (public.fam_is_admin(school_id));
commit;
