begin;
alter table public.posts add constraint fam_posts_pin_target_unique unique (id,school_id,author_id);
alter table public.memberships add column pinned_post_id uuid;
alter table public.memberships add constraint fam_member_pin_own_post
  foreign key (pinned_post_id,school_id,user_id)
  references public.posts(id,school_id,author_id) on delete set null (pinned_post_id);
-- Existing column-scoped UPDATE and INSERT permissions intentionally omit pinned_post_id.
create function fam_private.set_pinned_post(sid uuid, pid uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare caller uuid := auth.uid();
begin
  if caller is null then raise exception 'Not authorized' using errcode='42501'; end if;
  -- Verify approval before locking the post; deletion locks post then membership.
  perform 1 from public.memberships
    where school_id=sid and user_id=caller and status='approved';
  if not found then raise exception 'Not authorized' using errcode='42501'; end if;
  if pid is not null then
    if fam_private.effective_quota('database') >= 3 then
      raise exception 'Community quota limited' using errcode='P0001';
    end if;
    perform 1 from public.posts
      where id=pid and school_id=sid and author_id=caller and not is_repost
      for key share;
    if not found then raise exception 'Postingan tidak tersedia' using errcode='42501'; end if;
  end if;
  -- UPDATE serializes competing pins and rechecks approval under row lock.
  update public.memberships set pinned_post_id=pid where school_id=sid and user_id=caller and status='approved';
  if not found then raise exception 'Not authorized' using errcode='42501'; end if;
  return pid;
end;
$$;
revoke all on function fam_private.set_pinned_post(uuid,uuid) from public,anon,authenticated;
grant execute on function fam_private.set_pinned_post(uuid,uuid) to authenticated;
create function public.fam_set_pinned_post(sid uuid,pid uuid)
returns uuid language sql set search_path='' as $$ select fam_private.set_pinned_post(sid,pid); $$;
revoke all on function public.fam_set_pinned_post(uuid,uuid) from public,anon,authenticated;
grant execute on function public.fam_set_pinned_post(uuid,uuid) to authenticated;
commit;
