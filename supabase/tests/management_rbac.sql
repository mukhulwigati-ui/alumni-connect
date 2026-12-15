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
\ir fixtures.sql
-- u1 member, u2 member, u3 legacy admin, u4 pending, u5 other school.
-- Operator bootstrap (what the production bootstrap migration does for one verified user).
update public.fam_admins set management_role='super_admin'
 where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and user_id='20000000-0000-0000-0000-000000000003';
insert into public.fam_reports(school_id,post_id,reporter_id,reason)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','spam test');

set local role anon;
select pg_temp.denied('select public.fam_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','anon cannot read role');
select pg_temp.denied('select * from public.fam_admins','anon cannot read fam_admins');
reset role;

set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.denied('select * from public.fam_admins','member cannot read fam_admins');
select pg_temp.denied('update public.fam_admins set management_role=''super_admin''','member cannot write fam_admins');
select pg_temp.denied('insert into public.fam_admins(school_id,user_id,management_role) values (''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''super_admin'')','member cannot self-insert admin');
select pg_temp.ok(public.fam_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1') is null,'plain member has no role');
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''super_admin'',''self promote attempt'')','member cannot self-promote');
select pg_temp.denied('select public.fam_management_summary(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','member cannot read summary');
select pg_temp.denied('select * from public.fam_management_members(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','member cannot list members');

-- Super admin promotes u2 to moderator.
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok(public.fam_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1')='super_admin','super admin role visible');
select public.fam_change_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','moderator','assign moderator test');
select pg_temp.ok(exists(select 1 from public.fam_management_audit('7612b62c-9db4-46a8-8fb2-77be080e25d1')),'super admin sees audit');
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000004'',''admin'',''pending target test'')','target must be approved','22023');
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000003'',''member'',''self demote attempt'')','last super admin cannot self-demote');

-- Moderator: moderation only.
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(public.fam_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1')='moderator','moderator role visible');
select pg_temp.ok(not fam_private.fam_is_admin('7612b62c-9db4-46a8-8fb2-77be080e25d1'),'moderator is not legacy admin');
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''moderator'',''moderator escalation'')','moderator cannot assign roles');
select pg_temp.denied('select * from public.fam_management_members(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','moderator cannot list members');
select pg_temp.denied('select * from public.fam_management_audit(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','moderator cannot read audit');
select pg_temp.denied('select public.fam_dashboard(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','moderator cannot open admin dashboard');
select pg_temp.denied('select public.fam_set_media_quota_override(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',2,''moderator override attempt'')','moderator cannot set media override');
select pg_temp.ok(public.fam_management_summary('7612b62c-9db4-46a8-8fb2-77be080e25d1') ? 'open_reports','moderator sees report summary');
select pg_temp.ok(not (public.fam_management_summary('7612b62c-9db4-46a8-8fb2-77be080e25d1') ? 'approved'),'moderator summary hides member counts');
select pg_temp.ok((select count(*) from public.fam_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=1,'moderator reads pending reports');

-- Admin (created by super admin) cannot touch super admin, other admins or elevate.
reset role; set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select public.fam_change_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','admin','assign admin test');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.fam_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1')='admin','admin role visible');
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000003'',''member'',''admin removes super admin'')','admin cannot demote super admin');
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''admin'',''admin promotes admin'')','admin cannot create admin');
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''super_admin'',''admin self elevate'')','admin cannot self-elevate');
select pg_temp.denied('select * from public.fam_management_audit(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','admin cannot read audit');
select pg_temp.denied('select public.fam_set_media_quota_override(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',2,''admin override attempt'')','admin cannot set media override');
select pg_temp.ok(not exists(select 1 from public.fam_management_members('7612b62c-9db4-46a8-8fb2-77be080e25d1') where management_role in ('super_admin','admin')),'admin member list excludes privileged roles');

-- Cross-school isolation.
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000005';
select pg_temp.denied('select public.fam_management_summary(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','other-school member cannot read summary');

-- Last super admin protection with a second super admin.
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select public.fam_change_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','super_admin','second super admin');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select public.fam_change_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000003','member','demote with spare super');
reset role;
select pg_temp.ok((select count(*) from public.fam_admins where management_role='super_admin')=1,'exactly one super admin remains');
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.denied('select public.fam_change_management_role(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''member'',''sole super admin self demote'')','sole super admin cannot demote self');
reset role;
select pg_temp.ok((select count(*) from fam_private.management_role_audit)>=3,'role changes are audited');
rollback;
