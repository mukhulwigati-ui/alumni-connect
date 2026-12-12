begin;
create function public.post_hashtags(content text) returns text[]
language sql immutable parallel safe set search_path = '' as $$
  select coalesce(array_agg(distinct lower(m[1])), array[]::text[])
  from regexp_matches(content, '(?<![[:alnum:]_#])#([[:alnum:]_]{1,64})(?![[:alnum:]_])', 'g') m;
$$;
revoke all on function public.post_hashtags(text) from public, anon, authenticated;
grant execute on function public.post_hashtags(text) to authenticated;
alter table public.posts add column hashtags text[] generated always as (public.post_hashtags(body)) stored;
create index posts_hashtags_idx on public.posts using gin(hashtags);
create index posts_recent_hashtags_idx on public.posts(school_id, created_at desc)
  where cardinality(hashtags) > 0;

create function public.fam_trending(sid uuid)
returns table(tag text, total bigint)
language sql stable set search_path = '' as $$
  select h.tag, count(*) from public.posts p cross join lateral unnest(p.hashtags) h(tag)
  where p.school_id = sid and p.created_at >= statement_timestamp() - interval '7 days'
    and cardinality(p.hashtags) > 0
  group by h.tag order by count(*) desc, h.tag limit 10;
$$;
revoke all on function public.fam_trending(uuid) from public, anon, authenticated;
grant execute on function public.fam_trending(uuid) to authenticated;
commit;
