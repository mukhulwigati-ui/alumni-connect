begin;
create table fam_private.comment_views (
 comment_id uuid not null references public.post_comments(id) on delete cascade,
 viewer_id uuid not null references auth.users(id) on delete cascade,
 view_date date not null,
 primary key(comment_id,viewer_id,view_date)
);
alter table fam_private.comment_views enable row level security;
create index comment_views_viewer_idx on fam_private.comment_views(viewer_id);
alter table public.post_comments add column view_count bigint not null default 0;
create function fam_private.record_comment_views(ids uuid[]) returns table(comment_id uuid,view_count bigint)
language plpgsql security definer set search_path='' as $$
declare viewer uuid := auth.uid();
begin
 if viewer is null or coalesce(cardinality(ids),0) not between 1 and 30 then return; end if;
 with seen as (
 insert into fam_private.comment_views(comment_id,viewer_id,view_date)
 select c.id,viewer,(statement_timestamp() at time zone 'UTC')::date
 from public.post_comments c join public.posts p on p.id=c.post_id
 where c.id=any(ids) and c.author_id<>viewer and fam_private.is_approved_member(p.school_id)
 and fam_private.member_visible(p.school_id,p.author_id,true) and fam_private.member_visible(p.school_id,c.author_id,true)
 order by c.id on conflict do nothing returning comment_views.comment_id
 ) update public.post_comments c set view_count=c.view_count+1 from seen where c.id=seen.comment_id;
 return query select c.id,c.view_count from public.post_comments c join public.posts p on p.id=c.post_id
 where c.id=any(ids) and fam_private.is_approved_member(p.school_id)
 and fam_private.member_visible(p.school_id,p.author_id,true) and fam_private.member_visible(p.school_id,c.author_id,true);
end; $$;
revoke all on function fam_private.record_comment_views(uuid[]) from public,anon,authenticated;
grant execute on function fam_private.record_comment_views(uuid[]) to authenticated;
create function public.fam_record_comment_views(ids uuid[]) returns table(comment_id uuid,view_count bigint)
language sql set search_path='' as $$
 select v.* from fam_private.record_comment_views(array(select c.id from public.post_comments c where c.id=any(ids) and cardinality(ids) between 1 and 30)) v;
$$;
revoke all on function public.fam_record_comment_views(uuid[]) from public,anon,authenticated;
grant execute on function public.fam_record_comment_views(uuid[]) to authenticated;
revoke update on public.post_comments from anon,authenticated;
commit;
