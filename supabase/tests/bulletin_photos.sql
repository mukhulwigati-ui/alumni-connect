begin;
\ir fixtures.sql
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin if passed is distinct from true then raise exception 'FAIL: %',description; end if; end; $$;
create function pg_temp.denied(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when insufficient_privilege then null; end; $$;
insert into vault.decrypted_secrets values ('fam_r2_quota_secret','synthetic-quota-key-32-characters');
create function pg_temp.proof(kind text,target uuid,k uuid,old_key uuid) returns text
language sql security definer set search_path='' as $$
  select encode(extensions.hmac(convert_to('fam-r2-bulletin-attach-v1'||chr(10)||auth.uid()::text||chr(10)||kind||chr(10)||target::text||chr(10)||k::text||chr(10)||coalesce(old_key::text,''),'UTF8'),convert_to('synthetic-quota-key-32-characters','UTF8'),'sha256'),'hex');
$$;
insert into public.fam_announcements(id,school_id,title,body) values
 ('42000000-0000-0000-0000-000000000001','7612b62c-9db4-46a8-8fb2-77be080e25d1','Pengumuman','Teks lama'),
 ('42000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002','Lain','Teks lain');
insert into public.alumni_events(id,school_id,title,body,location,starts_at) values
 ('42000000-0000-0000-0000-000000000003','7612b62c-9db4-46a8-8fb2-77be080e25d1','Agenda','Teks lama','Jepara',now()+interval '1 day');
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok(photo_key is null,'old entries remain text only') from public.fam_announcements where id='42000000-0000-0000-0000-000000000001';
select pg_temp.denied($$update public.fam_announcements set photo_key=gen_random_uuid() where id='42000000-0000-0000-0000-000000000001'$$);
select pg_temp.ok(public.fam_reserve_bulletin_photo('announcement','42000000-0000-0000-0000-000000000002',null) is null,'admin cannot reserve for other school');
select public.fam_reserve_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',null) as k \gset
select pg_temp.ok(:'k'::uuid is not null,'admin reserves unique key');
select pg_temp.ok(not public.fam_set_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',:'k',null,null),'missing Worker proof denied');
select pg_temp.ok(not public.fam_set_bulletin_photo('agenda','42000000-0000-0000-0000-000000000003',:'k',null,pg_temp.proof('agenda','42000000-0000-0000-0000-000000000003',:'k',null)),'key bound to specific entry and kind');
select pg_temp.ok(public.fam_set_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',:'k',null,pg_temp.proof('announcement','42000000-0000-0000-0000-000000000001',:'k',null)),'signed attach succeeds');
select pg_temp.ok(photo_key=:'k'::uuid and body='Teks lama','existing text preserved') from public.fam_announcements where id='42000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.fam_reserve_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',null) is null,'stale replacement denied');
select public.fam_reserve_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',:'k') as replacement \gset
select pg_temp.ok(public.fam_set_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',:'replacement',:'k',pg_temp.proof('announcement','42000000-0000-0000-0000-000000000001',:'replacement',:'k')),'replacement succeeds');
select pg_temp.ok(not public.fam_set_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',:'k',:'replacement',pg_temp.proof('announcement','42000000-0000-0000-0000-000000000001',:'k',:'replacement')),'retired key cannot be reused');
select public.fam_reserve_bulletin_photo('agenda','42000000-0000-0000-0000-000000000003',null) as agenda_key \gset
select pg_temp.ok(public.fam_set_bulletin_photo('agenda','42000000-0000-0000-0000-000000000003',:'agenda_key',null,pg_temp.proof('agenda','42000000-0000-0000-0000-000000000003',:'agenda_key',null)),'agenda upload');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(photo_key=:'replacement'::uuid,'approved member reads image reference') from public.fam_announcements where id='42000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.fam_reserve_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',:'replacement') is null,'member cannot reserve');
select pg_temp.ok(not public.fam_set_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',null,:'replacement',null),'member cannot remove');
select pg_temp.denied('select * from fam_private.bulletin_photo_objects');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000004';
select pg_temp.ok(not exists(select 1 from public.fam_announcements),'pending cannot read images');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000005';
select pg_temp.ok(not exists(select 1 from public.fam_announcements where photo_key is not null),'other school cannot read images');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok(public.fam_set_bulletin_photo('announcement','42000000-0000-0000-0000-000000000001',null,:'replacement',null),'admin removes photo');
select pg_temp.ok(photo_key is null and body='Teks lama','remove photo preserves announcement') from public.fam_announcements where id='42000000-0000-0000-0000-000000000001';
reset role;
select pg_temp.ok((select count(*) from fam_private.bulletin_photo_objects)=3,'all versions tracked for safe cleanup');
insert into vault.decrypted_secrets values
  ('fam_r2_cleanup_secret','synthetic-cleanup-key-32-characters'),
  ('fam_r2_cleanup_url','https://dummy.workers.dev/media/internal/cleanup');
update fam_private.r2_cleanup_settings set mode='live';
update fam_private.bulletin_photo_objects set eligible_at=now()-interval '1 minute',created_at=now()-interval '2 hours';
select fam_private.dispatch_bulletin_photo_cleanup();
select pg_temp.ok((select count(*) from fam_private.bulletin_photo_objects where batch is not null)=2,'only retired objects selected for cleanup');
select pg_temp.ok((select batch is null from fam_private.bulletin_photo_objects where photo_key=:'agenda_key'),'currently attached agenda never queued');
do $$
declare b uuid; sig text;
begin
  select id into b from fam_private.bulletin_photo_cleanup_batches;
  sig:=encode(extensions.hmac(convert_to('fam-r2-bulletin-claim-v1'||chr(10)||b::text,'UTF8'),convert_to('synthetic-cleanup-key-32-characters','UTF8'),'sha256'),'hex');
  perform pg_temp.ok(fam_private.claim_bulletin_photo_cleanup(b,sig),'cleanup claim succeeds for retired photos');
  perform pg_temp.ok(not fam_private.claim_bulletin_photo_cleanup(b,sig),'cleanup cannot be replayed');
end;
$$;
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
delete from public.alumni_events where id='42000000-0000-0000-0000-000000000003';
reset role;
select fam_private.dispatch_bulletin_photo_cleanup();
select pg_temp.ok((select batch is not null from fam_private.bulletin_photo_objects where photo_key=:'agenda_key'),'deleting an agenda queues its former image');
rollback;
