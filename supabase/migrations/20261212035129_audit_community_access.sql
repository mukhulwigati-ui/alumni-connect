begin;
-- Preserve REST signatures while keeping authorization code out of exposed schemas.
alter function public.is_approved_member(uuid) set schema fam_private;
alter function public.fam_is_admin(uuid) set schema fam_private;
alter function public.fam_pending(uuid, integer) set schema fam_private;
alter function public.fam_decide(uuid, uuid, text) set schema fam_private;
alter function public.fam_manage_post(uuid, text, text) set schema fam_private;
alter function public.fam_report_post(uuid, text) set schema fam_private;
alter function public.fam_reports_pending(uuid) set schema fam_private;
alter function public.fam_resolve_report(uuid, bigint) set schema fam_private;

create function public.is_approved_member(target_school uuid) returns boolean
language sql stable set search_path = '' as $$ select fam_private.is_approved_member(target_school); $$;
create function public.fam_is_admin(sid uuid) returns boolean
language sql stable set search_path = '' as $$ select fam_private.fam_is_admin(sid); $$;
create function public.fam_pending(sid uuid, page_offset integer default 0)
returns table(user_id uuid, display_name text, graduation_year integer, city text, profession text)
language sql set search_path = '' as $$ select * from fam_private.fam_pending(sid, page_offset); $$;
create function public.fam_decide(sid uuid, target uuid, decision text) returns void
language sql set search_path = '' as $$ select fam_private.fam_decide(sid, target, decision); $$;
create function public.fam_manage_post(pid uuid, action text, new_body text default null) returns void
language sql set search_path = '' as $$ select fam_private.fam_manage_post(pid, action, new_body); $$;
create function public.fam_report_post(pid uuid, why text) returns void
language sql set search_path = '' as $$ select fam_private.fam_report_post(pid, why); $$;
create function public.fam_reports_pending(sid uuid)
returns table(id bigint, post_id uuid, reason text, body text)
language sql set search_path = '' as $$ select * from fam_private.fam_reports_pending(sid); $$;
create function public.fam_resolve_report(sid uuid, rid bigint) returns void
language sql set search_path = '' as $$ select fam_private.fam_resolve_report(sid, rid); $$;

revoke all on function
  public.is_approved_member(uuid), public.fam_is_admin(uuid), public.fam_pending(uuid, integer),
  public.fam_decide(uuid, uuid, text), public.fam_manage_post(uuid, text, text),
  public.fam_report_post(uuid, text), public.fam_reports_pending(uuid), public.fam_resolve_report(uuid, bigint),
  fam_private.is_approved_member(uuid), fam_private.fam_is_admin(uuid), fam_private.fam_pending(uuid, integer),
  fam_private.fam_decide(uuid, uuid, text), fam_private.fam_manage_post(uuid, text, text),
  fam_private.fam_report_post(uuid, text), fam_private.fam_reports_pending(uuid), fam_private.fam_resolve_report(uuid, bigint)
from public, anon, authenticated;
grant execute on function
  public.is_approved_member(uuid), public.fam_is_admin(uuid), public.fam_pending(uuid, integer),
  public.fam_decide(uuid, uuid, text), public.fam_manage_post(uuid, text, text),
  public.fam_report_post(uuid, text), public.fam_reports_pending(uuid), public.fam_resolve_report(uuid, bigint),
  fam_private.is_approved_member(uuid), fam_private.fam_is_admin(uuid), fam_private.fam_pending(uuid, integer),
  fam_private.fam_decide(uuid, uuid, text), fam_private.fam_manage_post(uuid, text, text),
  fam_private.fam_report_post(uuid, text), fam_private.fam_reports_pending(uuid), fam_private.fam_resolve_report(uuid, bigint)
to authenticated;

create or replace function fam_private.fam_manage_post(pid uuid, action text, new_body text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare p public.posts%rowtype;
begin
  select * into p from public.posts where id = pid for update;
  if not found or not fam_private.is_approved_member(p.school_id) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if action = 'edit' and p.author_id = auth.uid() and not p.is_repost and char_length(btrim(new_body)) between 1 and 5000 then
    update public.posts set body = btrim(new_body) where id = pid;
  elsif action = 'delete' and (p.author_id = auth.uid() or fam_private.fam_is_admin(p.school_id)) then
    delete from public.posts where id = pid;
  else
    raise exception 'Forbidden or invalid input' using errcode = '42501';
  end if;
end;
$$;
create function fam_private.audit_post_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null then
    insert into public.fam_post_audit(school_id, actor_id, post_id, action)
    values (old.school_id, auth.uid(), old.id, case when tg_op = 'DELETE' then 'delete' else 'edit' end);
  end if;
  return null;
end;
$$;
revoke all on function fam_private.audit_post_change() from public, anon, authenticated;
create trigger audit_post_delete after delete on public.posts
for each row execute function fam_private.audit_post_change();
create trigger audit_post_edit after update of body on public.posts
for each row when (old.body is distinct from new.body) execute function fam_private.audit_post_change();

create or replace function fam_private.fam_report_post(pid uuid, why text) returns void
language plpgsql security definer set search_path = '' as $$
declare sid uuid;
begin
  select p.school_id into sid from public.posts p where p.id = pid and p.author_id <> auth.uid()
    and fam_private.is_approved_member(p.school_id) and fam_private.member_visible(p.school_id, p.author_id, true);
  if not found then raise exception 'Forbidden' using errcode = '42501'; end if;
  insert into public.fam_reports(school_id, post_id, reporter_id, reason)
  values (sid, pid, auth.uid(), btrim(why)) on conflict (post_id, reporter_id) do nothing;
end;
$$;

alter policy membership_apply on public.memberships with check (user_id = (select auth.uid()) and status = 'pending');
alter policy membership_edit on public.memberships using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));
alter policy posts_create on public.posts with check (author_id = (select auth.uid()) and fam_private.is_approved_member(school_id));
alter policy posts_edit on public.posts using (author_id = (select auth.uid()) and fam_private.is_approved_member(school_id))
with check (author_id = (select auth.uid()) and fam_private.is_approved_member(school_id));
alter policy posts_delete on public.posts using (author_id = (select auth.uid()) and fam_private.is_approved_member(school_id));

alter policy comments_read on public.post_comments using (exists (
  select 1 from public.posts p where p.id = post_comments.post_id
    and fam_private.member_visible(p.school_id, post_comments.author_id, true)
));
alter policy comments_add on public.post_comments with check (
  author_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_comments.post_id)
  and (parent_id is null or exists (select 1 from public.post_comments c
    where c.id = post_comments.parent_id and c.post_id = post_comments.post_id))
);
alter policy likes_read on public.post_likes using (exists (
  select 1 from public.posts p where p.id = post_likes.post_id
    and fam_private.member_visible(p.school_id, post_likes.user_id, true)
));
alter policy likes_add on public.post_likes with check (
  user_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_likes.post_id)
);
alter policy likes_remove on public.post_likes using (user_id = (select auth.uid()));
alter policy bookmark_read on public.post_bookmarks using (
  user_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_bookmarks.post_id)
);
alter policy bookmark_add on public.post_bookmarks with check (
  user_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_bookmarks.post_id)
);
alter policy bookmark_remove on public.post_bookmarks using (user_id = (select auth.uid()));
alter policy read_reply_notifications on public.reply_notifications using (recipient_id = (select auth.uid()))
with check (recipient_id = (select auth.uid()));

alter policy fam_avatar_read on storage.objects using (
  bucket_id = 'fam-avatars' and exists (
    select 1 from public.memberships m
    where m.school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1' and m.status = 'approved'
      and storage.objects.name = m.user_id::text || '/avatar'
      and fam_private.is_approved_member(m.school_id)
  )
);

-- The initial development seed used a generated ID. The live FAM ID is already fixed.
insert into public.schools(id, name) values (
  '7612b62c-9db4-46a8-8fb2-77be080e25d1',
  'FAM (Forum Alumni Al Muttaqin) - Pondok Pesantren Al Muttaqin, Jepara'
) on conflict (id) do nothing;

revoke all on public.fam_admins, public.fam_admin_audit, public.fam_post_audit, public.fam_reports
from public, anon, authenticated;
revoke all on fam_private.post_views from public, anon, authenticated;
create index if not exists memberships_user_fkey_idx on public.memberships(user_id);
create index if not exists posts_membership_fkey_idx on public.posts(school_id, author_id);
create index if not exists post_bookmarks_post_fkey_idx on public.post_bookmarks(post_id);
create index if not exists post_comments_parent_idx on public.post_comments(parent_id, post_id) where parent_id is not null;
create index if not exists reply_notifications_comment_idx on public.reply_notifications(comment_id);
create index if not exists fam_admins_user_fkey_idx on public.fam_admins(user_id);
create index if not exists fam_reports_reporter_fkey_idx on public.fam_reports(reporter_id);
create index if not exists alumni_mentions_actor_idx on public.alumni_mentions(actor_id);
create index if not exists post_poll_votes_voter_idx on public.post_poll_votes(voter_id);
create index if not exists member_preferences_target_all_idx on public.member_preferences(school_id, target_id);
create index if not exists fam_announcements_author_idx on public.fam_announcements(author_id);
create index if not exists alumni_events_author_idx on public.alumni_events(author_id);

create or replace function fam_private.filter_mention_notification() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.comment_id is not null and exists (
    select 1 from public.reply_notifications r where r.recipient_id = new.recipient_id and r.comment_id = new.comment_id
  ) then return null; end if;
  if exists (
    select 1 from public.posts p where p.id = new.post_id
    and fam_private.visible_between(p.school_id, new.recipient_id, new.actor_id, true)
  ) then return new; end if;
  return null;
end;
$$;
commit;
