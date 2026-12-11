create table if not exists public.post_comments (
 id uuid primary key default gen_random_uuid(),
 post_id uuid not null references public.posts(id) on delete cascade,
 author_id uuid not null default auth.uid(),
 parent_id uuid,
 body text not null check (char_length(btrim(body)) between 1 and 4000),
 created_at timestamptz not null default now(),
 unique (id, post_id),
 foreign key (parent_id, post_id) references public.post_comments(id, post_id) on delete cascade
);
create table if not exists public.post_likes (
 post_id uuid not null references public.posts(id) on delete cascade,
 user_id uuid not null default auth.uid(),
 primary key(post_id,user_id)
);
alter table public.post_comments enable row level security;
alter table public.post_likes enable row level security;
create index if not exists post_comments_post_idx on public.post_comments(post_id,created_at);
revoke all on public.post_comments, public.post_likes from anon, authenticated;
grant select on public.post_comments, public.post_likes to authenticated;
grant insert(post_id,parent_id,body) on public.post_comments to authenticated;
grant insert(post_id) on public.post_likes to authenticated;
grant delete on public.post_likes to authenticated;
create policy comments_read on public.post_comments for select to authenticated using (exists(select 1 from public.posts p join public.memberships m on m.school_id=p.school_id where p.id=post_id and m.user_id=auth.uid() and m.status='approved'));
create policy comments_add on public.post_comments for insert to authenticated with check (author_id=auth.uid() and exists(select 1 from public.posts p join public.memberships m on m.school_id=p.school_id where p.id=post_id and m.user_id=auth.uid() and m.status='approved'));
create policy likes_read on public.post_likes for select to authenticated using (exists(select 1 from public.posts p join public.memberships m on m.school_id=p.school_id where p.id=post_id and m.user_id=auth.uid() and m.status='approved'));
create policy likes_add on public.post_likes for insert to authenticated with check (user_id=auth.uid() and exists(select 1 from public.posts p join public.memberships m on m.school_id=p.school_id where p.id=post_id and m.user_id=auth.uid() and m.status='approved'));
create policy likes_remove on public.post_likes for delete to authenticated using (user_id=auth.uid());
