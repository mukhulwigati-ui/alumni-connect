create extension if not exists pg_cron;
create table if not exists fam_private.retention_runs (
 run_at timestamptz primary key default now(), posts_deleted integer not null,
 post_views_deleted integer not null, comment_views_deleted integer not null,
 replies_deleted integer not null, mentions_deleted integer not null
);
alter table fam_private.retention_runs enable row level security;
revoke all on fam_private.retention_runs from public, anon, authenticated;
create or replace function fam_private.run_retention()
returns void language plpgsql security invoker set search_path = '' as $fn$
declare p integer; v integer; c integer; r integer; m integer;
begin
 if not pg_catalog.pg_try_advisory_xact_lock(73482031) then return; end if;
 delete from public.posts where id in (
  select x.id from public.posts x
  where x.created_at < now() - case when x.body like '[UMKM FAM]%' then interval '60 days' else interval '30 days' end
  and not coalesce(x.photo_attached,false)
  and not exists (select 1 from public.post_media pm where pm.post_id=x.id)
  and not exists (select 1 from public.fam_reports fr where fr.post_id=x.id and fr.resolved_at is null)
  order by x.created_at limit 500 for update of x skip locked
 );
 get diagnostics p = row_count;
 delete from fam_private.post_views where ctid in (select ctid from fam_private.post_views where view_date < (now() at time zone 'UTC')::date-7 limit 50000);
 get diagnostics v = row_count;
 delete from fam_private.comment_views where ctid in (select ctid from fam_private.comment_views where view_date < (now() at time zone 'UTC')::date-7 limit 50000);
 get diagnostics c = row_count;
 delete from public.reply_notifications n using public.post_comments pc
 where pc.id=n.comment_id and ((n.read_at is not null and n.read_at < now()-interval '14 days') or (n.read_at is null and pc.created_at < now()-interval '30 days'));
 get diagnostics r = row_count;
 delete from public.alumni_mentions where (read_at is not null and read_at < now()-interval '14 days') or (read_at is null and created_at < now()-interval '30 days');
 get diagnostics m = row_count;
 delete from fam_private.retention_runs where run_at < now()-interval '90 days';
 insert into fam_private.retention_runs(posts_deleted,post_views_deleted,comment_views_deleted,replies_deleted,mentions_deleted) values(p,v,c,r,m);
end;
$fn$;
revoke all on function fam_private.run_retention() from public,anon,authenticated;
select cron.schedule('fam-retention-daily','0 20 * * *','select fam_private.run_retention();');
