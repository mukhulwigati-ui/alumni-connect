begin;
\ir fixtures.sql
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin if passed is distinct from true then raise exception 'FAIL: %',description; end if; end; $$;
create function pg_temp.denied(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when insufficient_privilege then null; end; $$;
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
insert into public.post_comments(id,post_id,body) values
 ('41000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','Foto komentar');
select pg_temp.ok(not photo_attached and photo_key is not null,'new comments use generated photo key') from public.post_comments where id='41000000-0000-0000-0000-000000000001';
update public.post_comments set photo_attached=true where id='41000000-0000-0000-0000-000000000001';
select pg_temp.ok(photo_attached,'owner can attach') from public.post_comments where id='41000000-0000-0000-0000-000000000001';
select pg_temp.denied($$update public.post_comments set body='changed' where id='41000000-0000-0000-0000-000000000001'$$);
select pg_temp.denied($$update public.post_comments set photo_key=gen_random_uuid() where id='41000000-0000-0000-0000-000000000001'$$);
select pg_temp.denied($$insert into public.post_comments(id,post_id,body,photo_key) values ('41000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000001','fake key',gen_random_uuid())$$);
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(photo_attached,'visible member can read attached marker') from public.post_comments where id='41000000-0000-0000-0000-000000000001';
with touched as (update public.post_comments set photo_attached=true where id='41000000-0000-0000-0000-000000000001' returning id)
select pg_temp.ok(not exists(select 1 from touched),'other user cannot attach');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000004';
select pg_temp.ok(not exists(select 1 from public.post_comments where id='41000000-0000-0000-0000-000000000001'),'pending cannot read');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000005';
select pg_temp.ok(not exists(select 1 from public.post_comments where id='41000000-0000-0000-0000-000000000001'),'outsider cannot read');
reset role;
update public.post_comments set body='[Komentar dihapus oleh pengelola]' where id='41000000-0000-0000-0000-000000000001';
select pg_temp.ok(not photo_attached,'moderation clears marker') from public.post_comments where id='41000000-0000-0000-0000-000000000001';
select pg_temp.ok(exists(select 1 from fam_private.comment_photo_cleanup q join public.post_comments c using(photo_key) where c.id='41000000-0000-0000-0000-000000000001'),'moderation queues physical cleanup');
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
with touched as (update public.post_comments set photo_attached=true where id='41000000-0000-0000-0000-000000000001' returning id)
select pg_temp.ok(not exists(select 1 from touched),'cannot resurrect moderated image');
select pg_temp.denied('select * from fam_private.comment_photo_cleanup');
reset role;
rollback;
