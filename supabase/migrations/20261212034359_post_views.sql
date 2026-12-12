begin;
alter table public.posts add column view_count bigint not null default 0;
create table fam_private.post_views (
  post_id uuid not null references public.posts on delete cascade,
  viewer_id uuid not null references auth.users on delete cascade,
  view_date date not null,
  primary key (post_id, viewer_id, view_date)
);
alter table fam_private.post_views enable row level security;
create index post_views_date_idx on fam_private.post_views(view_date);
create index post_views_viewer_idx on fam_private.post_views(viewer_id);

create function fam_private.record_post_views(ids uuid[])
returns table(post_id uuid, view_count bigint)
language plpgsql security definer set search_path = '' as $$
declare viewer uuid := auth.uid();
begin
  if viewer is null or cardinality(ids) not between 1 and 30 then
    return;
  end if;

  with seen as (
    insert into fam_private.post_views(post_id, viewer_id, view_date)
    select p.id, viewer, (statement_timestamp() at time zone 'UTC')::date
    from public.posts p
    where p.id = any(ids) and p.author_id <> viewer and public.is_approved_member(p.school_id)
    order by p.id
    on conflict do nothing returning post_views.post_id
  )
  update public.posts p set view_count = p.view_count + 1
  from seen where p.id = seen.post_id;

  return query select p.id, p.view_count from public.posts p
  where p.id = any(ids) and public.is_approved_member(p.school_id);
end;
$$;
revoke all on function fam_private.record_post_views(uuid[]) from public, anon, authenticated;
grant execute on function fam_private.record_post_views(uuid[]) to authenticated;

create function public.fam_record_post_views(ids uuid[])
returns table(post_id uuid, view_count bigint)
language sql set search_path = '' as $$
  select v.* from fam_private.record_post_views(array(
    select p.id from public.posts p where p.id = any(ids) and cardinality(ids) between 1 and 30
  )) v;
$$;
revoke all on function public.fam_record_post_views(uuid[]) from public, anon, authenticated;
grant execute on function public.fam_record_post_views(uuid[]) to authenticated;
commit;
