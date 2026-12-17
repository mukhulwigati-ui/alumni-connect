begin;

-- Read-only projection for anonymous HTML. Existing mobile RPCs remain unchanged.
-- Never return comment text, individual interactions, author UUID or contact data.
create function fam_private.fam_public_story(post_id uuid, requested_status text)
returns table(id uuid, body text, created_at timestamptz, photo_attached boolean,
              status_id text, mention_handle text, likes bigint, replies bigint,
              reposts bigint, views bigint)
language sql stable security definer set search_path = '' as $$
  select s.id, s.body, s.created_at, s.photo_attached, p.status_id::text, m.mention_handle,
    (select count(*) from public.post_likes l where l.post_id=s.id),
    (select count(*) from public.post_comments c where c.post_id=s.id),
    (select count(*) from public.posts r where r.original_post_id=s.id),
    p.view_count
  from fam_private.shareable_posts s
  join public.posts p on p.id=s.id
  join public.memberships m on m.school_id=p.school_id and m.user_id=p.author_id
    and m.status='approved'
  where (select fam_private.effective_quota('database')) < 3
    and ((post_id is not null and requested_status is null and s.id=post_id)
      or (post_id is null and requested_status is not null
        and m.mention_handle ~ '^[a-z0-9_]{3,30}$'
        and p.status_id = case when requested_status ~ '^[1-9][0-9]{0,18}$'
          then case when requested_status::numeric <= 9223372036854775807
            then requested_status::bigint end end));
$$;
revoke all on function fam_private.fam_public_story(uuid,text) from public, anon, authenticated, service_role;
grant execute on function fam_private.fam_public_story(uuid,text) to anon, authenticated;

create function public.fam_public_story(post_id uuid, requested_status text)
returns table(id uuid, body text, created_at timestamptz, photo_attached boolean,
              status_id text, mention_handle text, likes bigint, replies bigint,
              reposts bigint, views bigint)
language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.fam_public_story(post_id, requested_status);
end;
revoke all on function public.fam_public_story(uuid,text) from public, anon, authenticated;
grant execute on function public.fam_public_story(uuid,text) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
