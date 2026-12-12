begin;
create index post_comments_cursor_idx on public.post_comments(post_id, created_at desc, id desc);
drop index if exists public.post_comments_feed_idx;

create function public.fam_post_metrics(ids uuid[])
returns table(post_id uuid, comments bigint, likes bigint, liked boolean, bookmarked boolean)
language sql stable set search_path = '' as $$
  select p.id, c.total, l.total, l.liked, exists (
    select 1 from public.post_bookmarks b where b.user_id = (select auth.uid()) and b.post_id = p.id
  )
  from public.posts p
  cross join lateral (
    select count(*) total from public.post_comments c where c.post_id = p.id
  ) c
  cross join lateral (
    select count(*) total, coalesce(bool_or(l.user_id = (select auth.uid())), false) liked
    from public.post_likes l where l.post_id = p.id
  ) l
  where cardinality(ids) between 1 and 30 and p.id = any(ids);
$$;
revoke all on function public.fam_post_metrics(uuid[]) from public, anon, authenticated;
grant execute on function public.fam_post_metrics(uuid[]) to authenticated;
commit;
