create index if not exists posts_school_feed_cursor_idx on public.posts (school_id, created_at desc, id desc);
create index if not exists post_comments_feed_idx on public.post_comments (post_id, created_at);
create index if not exists post_likes_feed_idx on public.post_likes (post_id);
