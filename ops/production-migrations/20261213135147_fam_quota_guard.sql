create table if not exists fam_private.quota_guard (
 singleton boolean primary key default true check(singleton),
 manual_mode integer not null default 0 check(manual_mode between 0 and 4),
 database_mode integer not null default 0 check(database_mode between 0 and 4),
 database_bytes bigint not null default 0,
 checked_at timestamptz not null default now()
);
insert into fam_private.quota_guard(singleton) values(true) on conflict do nothing;
alter table fam_private.quota_guard enable row level security;
revoke all on fam_private.quota_guard from public,anon,authenticated;
grant select(singleton,manual_mode,database_mode) on fam_private.quota_guard to authenticated,anon;
create policy quota_guard_read on fam_private.quota_guard for select to anon,authenticated using(singleton);
create or replace function public.fam_quota_mode() returns integer language sql stable security invoker set search_path='' as $$
 select coalesce((select greatest(manual_mode,database_mode) from fam_private.quota_guard where singleton),4);
$$;
revoke all on function public.fam_quota_mode() from public;
grant execute on function public.fam_quota_mode() to authenticated,anon;
create or replace function fam_private.refresh_quota_guard() returns void language sql security invoker set search_path='' as $$
 update fam_private.quota_guard set database_bytes=pg_catalog.pg_database_size(pg_catalog.current_database()), checked_at=now(),
 database_mode=case when pg_catalog.pg_database_size(pg_catalog.current_database())>=475000000 then 4 when pg_catalog.pg_database_size(pg_catalog.current_database())>=425000000 then 3 when pg_catalog.pg_database_size(pg_catalog.current_database())>=375000000 then 2 when pg_catalog.pg_database_size(pg_catalog.current_database())>=250000000 then 1 else 0 end where singleton;
$$;
revoke all on function fam_private.refresh_quota_guard() from public,anon,authenticated;
create policy quota_posts_read on public.posts as restrictive for select to authenticated using ((select public.fam_quota_mode())<4 or fam_private.fam_is_admin(school_id));
create policy quota_posts_insert on public.posts as restrictive for insert to authenticated with check ((select public.fam_quota_mode())<3 or fam_private.fam_is_admin(school_id));
create policy quota_posts_update on public.posts as restrictive for update to authenticated using ((select public.fam_quota_mode())<3 or fam_private.fam_is_admin(school_id)) with check ((select public.fam_quota_mode())<3 or fam_private.fam_is_admin(school_id));
create policy quota_comments_insert on public.post_comments as restrictive for insert to authenticated with check ((select public.fam_quota_mode())<3);
create policy quota_likes_insert on public.post_likes as restrictive for insert to authenticated with check ((select public.fam_quota_mode())<3);
create policy quota_bookmarks_insert on public.post_bookmarks as restrictive for insert to authenticated with check ((select public.fam_quota_mode())<3);
create policy quota_poll_insert on public.post_poll_votes as restrictive for insert to authenticated with check ((select public.fam_quota_mode())<3);
select fam_private.refresh_quota_guard();
select cron.schedule('fam-quota-guard-hourly','15 * * * *','select fam_private.refresh_quota_guard();');
