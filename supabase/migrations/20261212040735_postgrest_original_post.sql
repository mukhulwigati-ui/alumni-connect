begin;
-- A computed relationship disambiguates the two directions of the self-reference.
create function public.original_post(post public.posts) returns setof public.posts
rows 1 language sql stable set search_path = '' as $$
  select p.* from public.posts p
  where p.id = post.original_post_id and p.school_id = post.school_id;
$$;
revoke all on function public.original_post(public.posts) from public, anon, authenticated;
grant execute on function public.original_post(public.posts) to authenticated;
notify pgrst, 'reload schema';
commit;
