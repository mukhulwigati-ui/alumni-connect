begin;
alter table public.memberships add column bio text not null default '' check (char_length(bio) <= 160), add column cohort_number integer check (cohort_number between 1 and 999), add constraint membership_handle_format check (mention_handle ~ '^[a-z0-9_]{3,30}$');
grant update (bio, cohort_number, mention_handle) on public.memberships to authenticated;
grant insert (cohort_number) on public.memberships to authenticated;
create or replace function public.sync_alumni_mentions() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  source_post uuid;
  source_comment uuid;
  sid uuid;
  handles text[];
begin
  if tg_table_name = 'posts' then
    source_post := new.id;
    sid := new.school_id;
  else
    source_post := new.post_id;
    source_comment := new.id;
    select p.school_id into sid from public.posts p where p.id = source_post;
  end if;

  select array_agg(distinct lower(m[1])) into handles
  from regexp_matches(new.body, '(?<![[:alnum:]_@])@([a-z0-9_]{3,30})(?![[:alnum:]_])', 'gi') m;
  if tg_op = 'UPDATE' then
    delete from public.alumni_mentions n using public.memberships m
    where n.post_id = source_post and n.comment_id is not distinct from source_comment
      and m.school_id = sid and m.user_id = n.recipient_id
      and not coalesce(m.mention_handle = any(handles), false);
  end if;
  if handles is not null then
    insert into public.alumni_mentions(recipient_id, actor_id, post_id, comment_id)
    select m.user_id, new.author_id, source_post, source_comment from public.memberships m
    where m.school_id = sid and m.status = 'approved' and m.user_id <> new.author_id
      and m.mention_handle = any(handles)
    on conflict do nothing;
  end if;
  return new;
end;
$$;
revoke all on function public.sync_alumni_mentions() from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;
