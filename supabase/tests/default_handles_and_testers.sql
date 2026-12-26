begin;
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin
  if passed is distinct from true then raise exception 'FAIL: %', description; end if;
  raise notice 'PASS: %', description;
end; $$;
create function pg_temp.denied(statement text, description text, expected text default '42501')
returns void language plpgsql as $$
begin
  execute statement;
  raise exception 'FAIL: % (unexpected success)', description;
exception when others then
  if sqlstate <> expected then raise; end if;
  raise notice 'PASS: %', description;
end; $$;

insert into public.schools(id,name) values ('10000000-0000-0000-0000-000000000002','Other school');
insert into auth.users(id,email,email_confirmed_at) values
 ('20000000-0000-0000-0000-000000000001','ordinary@example.invalid',now()),
 ('20000000-0000-0000-0000-000000000002','TESTER@example.invalid',now()),
 ('20000000-0000-0000-0000-000000000003','waiting@example.invalid',null),
 ('20000000-0000-0000-0000-000000000004','short@example.invalid',now()),
 ('20000000-0000-0000-0000-000000000005','long@example.invalid',now()),
 ('20000000-0000-0000-0000-000000000006','otherlong@example.invalid',now()),
 ('20000000-0000-0000-0000-000000000007','unicode@example.invalid',now()),
 ('20000000-0000-0000-0000-000000000008','explicit@example.invalid',now());
insert into fam_private.fam_play_testers(email) values ('tester@example.invalid'),('waiting@example.invalid');
-- Explicit handle on an operator insert is retained, including a legacy name.
insert into public.memberships(school_id,user_id,display_name,mention_handle)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000008','Existing Member','alumni123');
select pg_temp.ok(exists(select 1 from public.memberships where mention_handle='alumni123'),'explicit existing-style handle preserved');

set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
insert into public.memberships(school_id,user_id,display_name)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1',auth.uid(),' Amin Fikri ');
select pg_temp.ok((select mention_handle='amin' and status='pending' from public.memberships where user_id=auth.uid()),'first-name handle and ordinary confirmed applicant remains pending');
select pg_temp.denied('update public.memberships set status=''approved'' where user_id=auth.uid()','ordinary user cannot self-approve');
select pg_temp.denied('select * from fam_private.fam_play_testers','ordinary user cannot enumerate allowlist');
select pg_temp.ok(not fam_private.is_verified_play_tester(),'ordinary user is not allowlisted');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(fam_private.is_verified_play_tester(),'verified exact email match, normalized case');
insert into public.memberships(school_id,user_id,display_name)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1',auth.uid(),E'AMIN\tAli');
select pg_temp.ok((select mention_handle='amin1' and status='approved' from public.memberships where user_id=auth.uid()),'verified tester approved, hidden pending name collision skipped');
select pg_temp.denied('select public.fam_dashboard(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','approved tester does not receive admin access');
select pg_temp.denied('update public.memberships set mention_handle=''amin'' where user_id=auth.uid()','cannot change to occupied username','23505');
insert into public.memberships(school_id,user_id,display_name)
values ('10000000-0000-0000-0000-000000000002',auth.uid(),'Amin Other');
select pg_temp.ok((select mention_handle='amin' and status='pending' from public.memberships where user_id=auth.uid() and school_id='10000000-0000-0000-0000-000000000002'),'same username permitted in separate school; no auto-approval outside FAM');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok(not fam_private.is_verified_play_tester(),'allowlisted email without verification is not authorized');
insert into public.memberships(school_id,user_id,display_name)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1',auth.uid(),'Amin Other');
select pg_temp.ok((select mention_handle='amin2' and status='pending' from public.memberships where user_id=auth.uid()),'third identical first name increments; unconfirmed tester remains pending');
select pg_temp.denied('insert into public.memberships(school_id,user_id,display_name,status) values (''10000000-0000-0000-0000-000000000002'',auth.uid(),''Fake Approve'',''approved'')','cannot submit arbitrary approved status');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
update public.memberships set mention_handle='amin_custom' where user_id=auth.uid() and school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1';
select pg_temp.ok((select mention_handle='amin_custom' from public.memberships where user_id=auth.uid() and school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1'),'owner can edit their own username');
update public.memberships set display_name='New Name' where user_id=auth.uid() and school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1';
select pg_temp.ok((select mention_handle='amin_custom' from public.memberships where user_id=auth.uid() and school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1'),'display-name edit does not change username');
with changes as (update public.memberships set mention_handle='hijack' where user_id='20000000-0000-0000-0000-000000000001' returning 1)
select pg_temp.ok((select count(*)=0 from changes),'tester cannot change another member username');

reset role;
reset request.jwt.claim.sub;
insert into public.memberships(school_id,user_id,display_name) values
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000004','Al'),
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000005','abcdefghijklmnopqrstuvwxyzabcdef Long'),
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000006','abcdefghijklmnopqrstuvwxyzabcdef Other'),
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000007','阿敏');
select pg_temp.ok(exists(select 1 from public.memberships where user_id='20000000-0000-0000-0000-000000000004' and mention_handle='al1'),'short name meets existing minimum');
select pg_temp.ok(exists(select 1 from public.memberships where user_id='20000000-0000-0000-0000-000000000005' and mention_handle='abcdefghijklmnopqrstuvwxyzabcd'),'long first name respects max length');
select pg_temp.ok(exists(select 1 from public.memberships where user_id='20000000-0000-0000-0000-000000000006' and mention_handle='abcdefghijklmnopqrstuvwxyzabc1'),'long collision suffix respects max length');
select pg_temp.ok(exists(select 1 from public.memberships where user_id='20000000-0000-0000-0000-000000000007' and mention_handle='anggota'),'unusable ASCII name gets valid fallback');
select pg_temp.ok(not exists(select 1 from public.fam_admins where user_id='20000000-0000-0000-0000-000000000002'),'no administrator role inserted');
select pg_temp.ok(not has_function_privilege('authenticated','fam_private.default_member_handle()','execute'),'trigger cannot be called as RPC');
set local role anon;
select pg_temp.denied('select fam_private.is_verified_play_tester()','anonymous cannot access private allowlist check');
reset role;
rollback;
