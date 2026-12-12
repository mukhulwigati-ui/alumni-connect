begin;
create function fam_private.reply_parent_visible(pid uuid, parent uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.post_comments c join public.posts p on c.post_id = p.id
    where p.id = pid and c.id = parent
      and fam_private.is_approved_member(p.school_id)
      and fam_private.member_visible(p.school_id, p.author_id, true)
      and fam_private.member_visible(p.school_id, c.author_id, true)
  );
$$;
revoke all on function fam_private.reply_parent_visible(uuid, uuid) from public, anon, authenticated;
grant execute on function fam_private.reply_parent_visible(uuid, uuid) to authenticated;
alter policy comments_add on public.post_comments with check (
  author_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_comments.post_id)
  and (parent_id is null or fam_private.reply_parent_visible(post_id, parent_id))
);
commit;
