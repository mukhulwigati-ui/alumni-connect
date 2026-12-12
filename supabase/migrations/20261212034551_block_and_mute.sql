begin;
create table public.member_preferences (
  school_id uuid not null,
  user_id uuid not null default auth.uid(),
  target_id uuid not null,
  kind text not null check (kind in ('block', 'mute')),
  primary key (school_id, user_id, target_id, kind),
  foreign key (school_id, user_id) references public.memberships on delete cascade,
  foreign key (school_id, target_id) references public.memberships on delete cascade,
  check (user_id <> target_id)
);
alter table public.member_preferences enable row level security;
create index member_preferences_target_idx on public.member_preferences(school_id, target_id, user_id) where kind = 'block';
revoke all on public.member_preferences from public, anon, authenticated;
grant select, delete on public.member_preferences to authenticated;
grant insert (school_id, target_id, kind) on public.member_preferences to authenticated;
create policy preferences_read on public.member_preferences for select to authenticated
using (user_id = (select auth.uid()));
create policy preferences_remove on public.member_preferences for delete to authenticated
using (user_id = (select auth.uid()));
create policy preferences_add on public.member_preferences for insert to authenticated
with check (user_id = (select auth.uid()) and public.is_approved_member(school_id) and exists (
  select 1 from public.memberships m where m.school_id = member_preferences.school_id
    and m.user_id = target_id and m.status = 'approved'
));

create function fam_private.visible_between(sid uuid, viewer uuid, target uuid, hide_mutes boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (
    select 1 from public.member_preferences p where p.school_id = sid and (
      (p.user_id = viewer and p.target_id = target and (p.kind = 'block' or hide_mutes))
      or (p.user_id = target and p.target_id = viewer and p.kind = 'block')
    )
  );
$$;
revoke all on function fam_private.visible_between(uuid,uuid,uuid,boolean) from public, anon, authenticated;

create function fam_private.member_visible(sid uuid, target uuid, hide_mutes boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and fam_private.visible_between(sid, auth.uid(), target, hide_mutes);
$$;
revoke all on function fam_private.member_visible(uuid,uuid,boolean) from public, anon, authenticated;
grant execute on function fam_private.member_visible(uuid,uuid,boolean) to authenticated;

create or replace function fam_private.poll_results(ids uuid[])
returns table(post_id uuid, choice integer, total bigint, selected boolean)
language sql stable security definer set search_path = '' as $$
  select v.post_id, v.choice, count(*), bool_or(v.voter_id = auth.uid())
  from public.post_poll_votes v join public.posts p on p.id = v.post_id
  where cardinality(ids) between 1 and 30 and v.post_id = any(ids)
    and public.is_approved_member(p.school_id)
    and fam_private.member_visible(p.school_id, p.author_id, true)
  group by v.post_id, v.choice;
$$;

create function fam_private.preference_list(sid uuid)
returns table(target_id uuid, kind text, display_name text)
language sql stable security definer set search_path = '' as $$
  select p.target_id, p.kind, m.display_name from public.member_preferences p
  join public.memberships m on m.school_id = p.school_id and m.user_id = p.target_id
  where p.school_id = sid and p.user_id = auth.uid() and public.is_approved_member(sid)
  order by p.kind, m.display_name, p.target_id;
$$;
revoke all on function fam_private.preference_list(uuid) from public, anon, authenticated;
grant execute on function fam_private.preference_list(uuid) to authenticated;
create function public.fam_member_preferences(sid uuid)
returns table(target_id uuid, kind text, display_name text)
language sql stable set search_path = '' as $$ select * from fam_private.preference_list(sid); $$;
revoke all on function public.fam_member_preferences(uuid) from public, anon, authenticated;
grant execute on function public.fam_member_preferences(uuid) to authenticated;

alter policy membership_read on public.memberships using (
  user_id = (select auth.uid()) or (status = 'approved' and public.is_approved_member(school_id)
    and fam_private.member_visible(school_id, user_id, false))
);
alter policy posts_read on public.posts using (
  public.is_approved_member(school_id) and fam_private.member_visible(school_id, author_id, true)
);
alter policy comments_read on public.post_comments using (exists (
  select 1 from public.posts p where p.id = post_id and fam_private.member_visible(p.school_id, author_id, true)
));
alter policy comments_add on public.post_comments with check (
  author_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_id)
  and (parent_id is null or exists (select 1 from public.post_comments c where c.id = parent_id))
);
alter policy likes_read on public.post_likes using (exists (
  select 1 from public.posts p where p.id = post_id and fam_private.member_visible(p.school_id, user_id, true)
));
alter policy own_reply_notifications on public.reply_notifications using (
  recipient_id = (select auth.uid()) and exists (select 1 from public.post_comments c where c.id = comment_id)
);
alter policy mentions_inbox on public.alumni_mentions using (
  recipient_id = (select auth.uid()) and exists (
    select 1 from public.posts p where p.id = post_id and fam_private.member_visible(p.school_id, actor_id, true)
  )
);

create or replace function public.notify_fam_reply() returns trigger
language plpgsql security definer set search_path = '' as $$
declare sid uuid;
begin
  select p.school_id into sid from public.posts p where p.id = new.post_id;
  insert into public.reply_notifications(recipient_id, comment_id)
  select distinct r.recipient, new.id from (
    select author_id as recipient from public.posts where id = new.post_id
    union select author_id from public.post_comments where id = new.parent_id
  ) r
  where r.recipient <> new.author_id
    and fam_private.visible_between(sid, r.recipient, new.author_id, true)
  on conflict do nothing;
  return new;
end;
$$;

create function fam_private.filter_mention_notification() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (
    select 1 from public.posts p where p.id = new.post_id
    and fam_private.visible_between(p.school_id, new.recipient_id, new.actor_id, true)
  ) then return new; end if;
  return null;
end;
$$;
revoke all on function fam_private.filter_mention_notification() from public, anon, authenticated;
create trigger filter_mention_notification before insert on public.alumni_mentions
for each row execute function fam_private.filter_mention_notification();
commit;
