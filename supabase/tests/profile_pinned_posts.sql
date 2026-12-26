begin;
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin if passed is distinct from true then raise exception 'FAIL: %', description; end if; end; $$;
create function pg_temp.denied(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when insufficient_privilege then null; end; $$;
insert into public.schools(id,name) values ('11000000-0000-0000-0000-000000000001','Pin school'), ('11000000-0000-0000-0000-000000000002','Other pin school');
insert into auth.users(id,email) values ('21000000-0000-0000-0000-000000000001','pin-owner@example.invalid'), ('21000000-0000-0000-0000-000000000002','pin-viewer@example.invalid'), ('21000000-0000-0000-0000-000000000003','pin-pending@example.invalid');
insert into public.memberships(school_id,user_id,display_name,status) values
 ('11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000001','Pin Owner','approved'),
 ('11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000002','Pin Viewer','approved'),
 ('11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000003','Pin Pending','pending'),
 ('11000000-0000-0000-0000-000000000002','21000000-0000-0000-0000-000000000001','Pin Owner','approved');
insert into public.posts(id,school_id,author_id,body) values
 ('31000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000001','My post'),
 ('31000000-0000-0000-0000-000000000002','11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000001','[UMKM FAM] My promotion'),
 ('31000000-0000-0000-0000-000000000003','11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000002','Other person'),
 ('31000000-0000-0000-0000-000000000004','11000000-0000-0000-0000-000000000002','21000000-0000-0000-0000-000000000001','Other school');
insert into public.posts(id,school_id,author_id,body,is_repost,original_post_id) values
 ('31000000-0000-0000-0000-000000000005','11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000001','',true,'31000000-0000-0000-0000-000000000003');
set local role anon;
select pg_temp.denied('select public.fam_set_pinned_post(''11000000-0000-0000-0000-000000000001'',null)');
reset role;
set local role authenticated;
set local request.jwt.claim.sub='21000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.fam_set_pinned_post('11000000-0000-0000-0000-000000000001','31000000-0000-0000-0000-000000000001')='31000000-0000-0000-0000-000000000001','owner pin');
select pg_temp.denied('select public.fam_set_pinned_post(''11000000-0000-0000-0000-000000000001'',''31000000-0000-0000-0000-000000000003'')');
select pg_temp.denied('select public.fam_set_pinned_post(''11000000-0000-0000-0000-000000000001'',''31000000-0000-0000-0000-000000000004'')');
select pg_temp.denied('select public.fam_set_pinned_post(''11000000-0000-0000-0000-000000000001'',''31000000-0000-0000-0000-000000000005'')');
select pg_temp.denied('update public.memberships set pinned_post_id=null where user_id=auth.uid()');
select pg_temp.ok(public.fam_set_pinned_post('11000000-0000-0000-0000-000000000001','31000000-0000-0000-0000-000000000002')='31000000-0000-0000-0000-000000000002','replace with promotion');
set local request.jwt.claim.sub='21000000-0000-0000-0000-000000000002';
select pg_temp.ok(exists(select 1 from public.memberships m join public.posts p on p.id=m.pinned_post_id where m.user_id='21000000-0000-0000-0000-000000000001' and p.id='31000000-0000-0000-0000-000000000002'),'visitor sees pin via RLS');
select pg_temp.denied('select public.fam_set_pinned_post(''11000000-0000-0000-0000-000000000001'',''31000000-0000-0000-0000-000000000002'')');
insert into public.member_preferences(school_id,target_id,kind) values ('11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000001','mute');
select pg_temp.ok(not exists(select 1 from public.posts where id='31000000-0000-0000-0000-000000000002'),'muted pin content hidden');
delete from public.member_preferences where kind='mute';
insert into public.member_preferences(school_id,target_id,kind) values ('11000000-0000-0000-0000-000000000001','21000000-0000-0000-0000-000000000001','block');
select pg_temp.ok(not exists(select 1 from public.memberships where user_id='21000000-0000-0000-0000-000000000001'),'blocked member hidden');
set local request.jwt.claim.sub='21000000-0000-0000-0000-000000000003';
select pg_temp.denied('select public.fam_set_pinned_post(''11000000-0000-0000-0000-000000000001'',null)');
set local request.jwt.claim.sub='21000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.fam_set_pinned_post('11000000-0000-0000-0000-000000000001',null) is null,'owner unpin');
select public.fam_set_pinned_post('11000000-0000-0000-0000-000000000001','31000000-0000-0000-0000-000000000002');
delete from public.posts where id='31000000-0000-0000-0000-000000000002';
select pg_temp.ok((select pinned_post_id is null from public.memberships where school_id='11000000-0000-0000-0000-000000000001' and user_id=auth.uid()),'delete clears pin');
rollback;
