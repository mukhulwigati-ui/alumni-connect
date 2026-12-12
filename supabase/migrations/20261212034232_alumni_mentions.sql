begin;
create sequence public.alumni_mention_number;
alter table public.memberships
  add column mention_handle text not null default ('alumni' || nextval('public.alumni_mention_number'));
alter sequence public.alumni_mention_number owned by public.memberships.mention_handle;
grant usage on sequence public.alumni_mention_number to authenticated;
create unique index memberships_mention_handle_idx on public.memberships(school_id, mention_handle);

create table public.alumni_mentions (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references auth.users on delete cascade,
  actor_id uuid not null references auth.users on delete cascade,
  post_id uuid not null references public.posts on delete cascade,
  comment_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (comment_id, post_id) references public.post_comments(id, post_id) on delete cascade,
  unique nulls not distinct (recipient_id, post_id, comment_id)
);
alter table public.alumni_mentions enable row level security;
revoke all on public.alumni_mentions from public, anon, authenticated;
grant select, update (read_at) on public.alumni_mentions to authenticated;
create index alumni_mentions_inbox_idx on public.alumni_mentions(recipient_id, created_at desc);
create index alumni_mentions_source_idx on public.alumni_mentions(post_id, comment_id);
create policy mentions_inbox on public.alumni_mentions for select to authenticated
using (recipient_id = (select auth.uid()) and exists (select 1 from public.posts p where p.id = post_id));
create policy mentions_mark_read on public.alumni_mentions for update to authenticated
using (recipient_id = (select auth.uid())) with check (recipient_id = (select auth.uid()));

create function public.sync_alumni_mentions() returns trigger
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
  from regexp_matches(new.body, '(?<![[:alnum:]_@])@(alumni[0-9]+)(?![[:alnum:]_])', 'gi') m;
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
create trigger sync_post_mentions after insert or update of body on public.posts
for each row execute function public.sync_alumni_mentions();
create trigger sync_comment_mentions after insert on public.post_comments
for each row execute function public.sync_alumni_mentions();
create trigger dispatch_mention_push after insert on public.alumni_mentions
for each row execute function public.dispatch_reply_push();
commit;
