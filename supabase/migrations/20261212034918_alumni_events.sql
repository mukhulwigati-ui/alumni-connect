begin;
create table public.alumni_events (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools on delete cascade,
  author_id uuid default auth.uid() references auth.users on delete set null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  body text not null check (char_length(btrim(body)) between 1 and 5000),
  location text not null check (char_length(btrim(location)) between 1 and 200),
  starts_at timestamptz not null,
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  check (ends_at is null or ends_at > starts_at)
);
create index alumni_events_list_idx on public.alumni_events(school_id, starts_at, id);
alter table public.alumni_events enable row level security;
revoke all on public.alumni_events from public, anon, authenticated;
grant select, delete on public.alumni_events to authenticated;
grant insert (school_id, title, body, location, starts_at, ends_at),
  update (title, body, location, starts_at, ends_at) on public.alumni_events to authenticated;
create policy events_read on public.alumni_events for select to authenticated
using (public.is_approved_member(school_id));
create policy events_publish on public.alumni_events for insert to authenticated
with check (public.fam_is_admin(school_id) and author_id = (select auth.uid()));
create policy events_edit on public.alumni_events for update to authenticated
using (public.fam_is_admin(school_id)) with check (public.fam_is_admin(school_id));
create policy events_remove on public.alumni_events for delete to authenticated
using (public.fam_is_admin(school_id));
commit;
