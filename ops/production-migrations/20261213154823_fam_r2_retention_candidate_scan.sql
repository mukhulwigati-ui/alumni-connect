create table if not exists fam_private.r2_retention_candidates (
 post_id uuid primary key references public.posts(id) on delete cascade,
 discovered_at timestamptz not null default now()
);
alter table fam_private.r2_retention_candidates enable row level security;
revoke all on fam_private.r2_retention_candidates from public,anon,authenticated;
create or replace function fam_private.scan_r2_retention() returns integer language plpgsql security invoker set search_path='' as $$
declare n integer;
begin
 if not pg_catalog.pg_try_advisory_xact_lock(73482032) then return 0; end if;
 delete from fam_private.r2_retention_candidates q where not exists (
 select 1 from public.posts p where p.id=q.post_id and p.photo_attached
 and p.created_at < now()-case when p.body like '[UMKM FAM]%' then interval '60 days' else interval '30 days' end
 and not exists(select 1 from public.fam_reports r where r.post_id=p.id and r.resolved_at is null)
 and not exists(select 1 from public.post_media m where m.post_id=p.id));
 insert into fam_private.r2_retention_candidates(post_id)
 select p.id from public.posts p where p.photo_attached
 and p.created_at < now()-case when p.body like '[UMKM FAM]%' then interval '60 days' else interval '30 days' end
 and not exists(select 1 from public.fam_reports r where r.post_id=p.id and r.resolved_at is null)
 and not exists(select 1 from public.post_media m where m.post_id=p.id)
 and not exists(select 1 from fam_private.r2_retention_candidates q where q.post_id=p.id)
 order by p.created_at limit 100 on conflict do nothing;
 get diagnostics n=row_count; return n;
end;$$;
revoke all on function fam_private.scan_r2_retention() from public,anon,authenticated;
select cron.schedule('fam-r2-retention-scan','10 20 * * *','select fam_private.scan_r2_retention()');
