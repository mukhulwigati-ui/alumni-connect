begin;
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin
  if passed is distinct from true then raise exception 'FAIL: %', description; end if;
  raise notice 'PASS: %', description;
end; $$;
create function pg_temp.denied(statement text, description text) returns void language plpgsql as $$
begin
  execute statement;
  raise exception 'FAIL: % (unexpected success)', description;
exception when insufficient_privilege then
  raise notice 'PASS: %', description;
end; $$;
\ir fixtures.sql

-- Fixture user 3 admin, user 2 moderator, user 1 ordinary member.
insert into public.fam_admins(school_id,user_id,management_role) values
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','moderator');
insert into public.fam_reports(school_id,post_id,reporter_id,reason,resolved_by,resolved_at) values
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Admin own recent','20000000-0000-0000-0000-000000000003',now()-interval '1 day'),
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','30000000-0000-0000-0000-000000000003','20000000-0000-0000-0000-000000000001','Admin old report','20000000-0000-0000-0000-000000000003',now()-interval '8 days'),
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','Moderator own recent','20000000-0000-0000-0000-000000000002',now()-interval '1 hour'),
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','Open report',null,null),
 ('10000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000005','Other school','20000000-0000-0000-0000-000000000003',now());

set local role anon;
select pg_temp.denied('select * from public.fam_my_resolved_reports(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','anonymous denied');
reset role;
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.denied('select * from public.fam_my_resolved_reports(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','ordinary member denied');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok((select count(*) from public.fam_my_resolved_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=1,'admin sees one own recent report');
select pg_temp.ok((select reason from public.fam_my_resolved_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1'))='Admin own recent','admin excludes open, old, other actor reports');
select pg_temp.ok((select count(*) from public.fam_my_resolved_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1',1))=0,'stable pagination');
select pg_temp.denied('select * from public.fam_my_resolved_reports(''10000000-0000-0000-0000-000000000002'')','cross-school denied');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select reason from public.fam_my_resolved_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1'))='Moderator own recent','moderator sees own resolution only');
reset role;
delete from public.fam_admins where user_id='20000000-0000-0000-0000-000000000002';
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.denied('select * from public.fam_my_resolved_reports(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')','revoked moderator denied immediately');
reset role;
rollback;
