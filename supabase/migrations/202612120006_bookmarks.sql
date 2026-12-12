create table if not exists public.post_bookmarks (
 user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 post_id uuid not null references public.posts(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(user_id, post_id)
);
alter table public.post_bookmarks enable row level security;
revoke all on public.post_bookmarks from anon, authenticated;
grant select, delete on public.post_bookmarks to authenticated;
grant insert(post_id) on public.post_bookmarks to authenticated;
create policy bookmark_read on public.post_bookmarks for select to authenticated using (user_id = auth.uid() and exists (select 1 from public.posts p where p.id = post_id));
create policy bookmark_add on public.post_bookmarks for insert to authenticated with check (user_id = auth.uid() and exists (select 1 from public.posts p join public.memberships m on m.school_id=p.school_id where p.id=post_id and m.user_id=auth.uid() and m.status='approved'));
create policy bookmark_remove on public.post_bookmarks for delete to authenticated using (user_id=auth.uid());
create index if not exists bookmarks_user_time_idx on public.post_bookmarks(user_id, created_at desc, post_id);
