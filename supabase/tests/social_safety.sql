begin;
\ir fixtures.sql
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin if passed is distinct from true then raise exception 'FAIL: %',description; end if; end; $$;
create function pg_temp.denied(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when insufficient_privilege then null; end; $$;
create function pg_temp.invalid(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when invalid_parameter_value then null; end; $$;
insert into public.fam_admins(school_id,user_id,management_role) values
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','moderator');
set local role anon;
select pg_temp.denied('select public.fam_terms_receipt(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''2026-12-26'',true)');
select pg_temp.denied('select public.fam_report_profile(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''Anonymous abuse'')');
select pg_temp.denied('select * from public.fam_profile_activity_counts(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'')');
reset role;
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.ok(not public.fam_terms_receipt('7612b62c-9db4-46a8-8fb2-77be080e25d1','2026-12-26',false),'no implicit terms acceptance');
select pg_temp.ok(public.fam_terms_receipt('7612b62c-9db4-46a8-8fb2-77be080e25d1','2026-12-26',true),'explicit current receipt');
select pg_temp.ok(public.fam_terms_receipt('7612b62c-9db4-46a8-8fb2-77be080e25d1','2026-12-26',false),'receipt persists');
select pg_temp.invalid('select public.fam_terms_receipt(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''2026-12-22'',true)');
select pg_temp.denied('select * from fam_private.terms_receipts');
select pg_temp.denied('select * from fam_private.profile_reports');
select pg_temp.denied('select * from public.fam_pending_profile_reports(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')');
select pg_temp.denied('select public.fam_resolve_profile_report(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',1)');
select pg_temp.denied('select public.fam_report_profile(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''Cannot report self'')');
select pg_temp.denied('select public.fam_report_profile(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000004'',''Pending not visible'')');
select pg_temp.denied('select public.fam_report_profile(''10000000-0000-0000-0000-000000000002'',''20000000-0000-0000-0000-000000000005'',''Cannot report outside school'')');
select public.fam_report_profile('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','Test report reason');
select public.fam_report_profile('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','Repeated test report');
select pg_temp.ok((select posts from public.fam_profile_activity_counts('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001'))=2,'exact post totals');
select pg_temp.ok(not exists(select * from public.fam_profile_activity_counts('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000005')),'no cross-school profile metrics');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(not public.fam_terms_receipt('7612b62c-9db4-46a8-8fb2-77be080e25d1','2026-12-26',false),'different user has no receipt');
select pg_temp.ok(not exists(select * from public.fam_pending_profile_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1')),'moderator cannot see own report');
select pg_temp.ok((public.fam_management_summary('7612b62c-9db4-46a8-8fb2-77be080e25d1')->>'open_profile_reports')::int=0,'moderator count excludes own report');
select pg_temp.denied('select * from public.fam_pending_profile_reports(''10000000-0000-0000-0000-000000000002'')');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok((select count(*) from public.fam_pending_profile_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=1,'duplicate open report coalesced; admin sees queue');
select pg_temp.ok((public.fam_management_summary('7612b62c-9db4-46a8-8fb2-77be080e25d1')->>'open_profile_reports')::int=1,'separate exact count scoped to admin');
select pg_temp.ok((public.fam_management_summary('7612b62c-9db4-46a8-8fb2-77be080e25d1')->>'open_reports')::int=0,'post-report total remains distinct');
select pg_temp.ok((select body from public.fam_pending_profile_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1'))='Test Alumni 2','only public display name returned');
select public.fam_resolve_profile_report('7612b62c-9db4-46a8-8fb2-77be080e25d1',(select id from public.fam_pending_profile_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1')));
select pg_temp.ok(not exists(select * from public.fam_pending_profile_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1')),'resolution removes report from queue');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.invalid('select public.fam_report_profile(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''Rate limited repeat after resolution'')');
select public.fam_report_profile('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000003','Second target report');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select count(*) from public.fam_pending_profile_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=1,'moderator can review another account');
select public.fam_resolve_profile_report('7612b62c-9db4-46a8-8fb2-77be080e25d1',(select id from public.fam_pending_profile_reports('7612b62c-9db4-46a8-8fb2-77be080e25d1')));
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000004';
select pg_temp.denied('select public.fam_terms_receipt(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''2026-12-26'',true)');
select pg_temp.denied('select public.fam_report_profile(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''Pending cannot report'')');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
insert into public.member_preferences(school_id,target_id,kind) values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','block');
select pg_temp.denied('select public.fam_report_profile(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''Blocked profile hidden'')');
select pg_temp.ok(not exists(select * from public.fam_profile_activity_counts('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002')),'blocked profile metrics hidden');
reset role;
rollback;
