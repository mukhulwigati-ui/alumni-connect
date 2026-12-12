begin;
alter table public.posts
  add column original_post_id uuid references public.posts(id) on delete set null,
  add column is_repost boolean not null default false;
alter table public.posts drop constraint posts_body_check;
alter table public.posts add constraint posts_body_check
  check ((is_repost and body = '') or (not is_repost and char_length(body) between 1 and 5000));

create index posts_original_idx on public.posts(original_post_id) where original_post_id is not null;
create unique index posts_one_repost_idx on public.posts(author_id, original_post_id) where is_repost;
grant insert (original_post_id, is_repost) on public.posts to authenticated;

create function public.validate_post_reference() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.original_post_id is null then
    if new.is_repost then raise exception 'A repost requires an original post' using errcode = '23514'; end if;
  elsif not exists (
    select 1 from public.posts p where p.id = new.original_post_id
      and p.school_id = new.school_id and not p.is_repost
  ) then
    raise exception 'Original post is unavailable' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function public.validate_post_reference() from public, anon, authenticated;
create trigger validate_post_reference before insert on public.posts
for each row execute function public.validate_post_reference();
commit;
