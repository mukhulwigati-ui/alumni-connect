begin;
\ir fixtures.sql
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin if passed is distinct from true then raise exception 'FAIL: %',description; end if; end; $$;
create function pg_temp.denied(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when insufficient_privilege then null; end; $$;
create function pg_temp.invalid(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when invalid_parameter_value then null; end; $$;
-- A moderator who participates in a conversation must not resolve its own reports.
insert into public.fam_admins(school_id,user_id,management_role) values
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','moderator');
set local role anon;
select pg_temp.denied('select public.fam_dm_threads(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')');
select pg_temp.denied('select public.fam_dm_unread(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')');
select pg_temp.denied('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''anonymous'')');
reset role;
insert into auth.users(id) values ('20000000-0000-0000-0000-000000000006');
insert into public.memberships(school_id,user_id,display_name,status) values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000006','Unrelated member','approved');
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.denied('select * from fam_private.direct_messages');
select pg_temp.denied('select * from fam_private.direct_message_reports');
select pg_temp.denied('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''No terms receipt'')');
select pg_temp.ok(public.fam_terms_receipt('7612b62c-9db4-46a8-8fb2-77be080e25d1','2026-12-26',true),'accept current terms');
select pg_temp.denied('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000004'',''Pending recipient'')');
select pg_temp.denied('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000005'',''Other school'')');
select pg_temp.denied('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''Self'')');
select pg_temp.invalid('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''  '')');
select pg_temp.invalid('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',repeat(''x'',2001))');
select pg_temp.invalid('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''data:image/png;base64,xx'')');
select public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','Hello alumni') as first_id \gset
select public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','Selected report content') as report_id \gset
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=0,'sender has no unread');
select pg_temp.ok(jsonb_array_length(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002'))=2,'sender history');
select pg_temp.ok(jsonb_array_length(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:report_id))=1,'cursor');
select pg_temp.invalid(format('select public.fam_dm_mark_read(%L,%L,%s)','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:first_id));
select pg_temp.denied(format('select public.fam_dm_report(%L,%s,%L)','7612b62c-9db4-46a8-8fb2-77be080e25d1',:report_id,'Report own sent message'));

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=2,'recipient unread exact');
select pg_temp.ok((public.fam_dm_threads('7612b62c-9db4-46a8-8fb2-77be080e25d1')->0->>'unread')::int=2,'thread unread exact');
select pg_temp.ok(not ((public.fam_dm_threads('7612b62c-9db4-46a8-8fb2-77be080e25d1')->0) ? 'body'),'no body in inbox notification/list');
select pg_temp.ok(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001')->0->>'body'='Selected report content','recipient message');
select public.fam_dm_mark_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',:first_id);
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=1,'read through exact id');
select public.fam_dm_mark_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',:report_id);
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=0,'all read');
select pg_temp.ok(public.fam_terms_receipt('7612b62c-9db4-46a8-8fb2-77be080e25d1','2026-12-26',true),'peer accepts terms');
select public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','Reply') as reply_id \gset
select public.fam_dm_report('7612b62c-9db4-46a8-8fb2-77be080e25d1',:report_id,'Selected abuse reason');
select public.fam_dm_report('7612b62c-9db4-46a8-8fb2-77be080e25d1',:report_id,'Repeated reason');
select pg_temp.denied('select public.fam_dm_reports_pending(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000006';
select pg_temp.ok(jsonb_array_length(public.fam_dm_threads('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=0,'ordinary unrelated member cannot list conversation');
select pg_temp.ok(jsonb_array_length(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001'))=0,'ordinary unrelated member cannot read conversation');
select pg_temp.denied('select public.fam_dm_reports_pending(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok(jsonb_array_length(public.fam_dm_threads('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=0,'admin not thread participant');
select pg_temp.ok(jsonb_array_length(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001'))=0,'admin cannot read other messages');
select pg_temp.denied(format('select public.fam_dm_report(%L,%s,%L)','7612b62c-9db4-46a8-8fb2-77be080e25d1',:report_id,'Unrelated report'));
select pg_temp.denied('select public.fam_dm_reports_pending(''10000000-0000-0000-0000-000000000002'')');
select pg_temp.ok(jsonb_array_length(public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=1,'single selected report');
select pg_temp.ok((public.fam_management_summary('7612b62c-9db4-46a8-8fb2-77be080e25d1')->>'open_message_reports')::int=1,'exact dashboard count');
select pg_temp.ok(public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1')->0->>'body'='Selected report content','only reported message disclosed');
select pg_temp.ok(not ((public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1')->0) ? 'recipient_id'),'no reporter recipient id');
select (public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1')->0->>'id')::bigint as queue_id \gset

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.ok(jsonb_array_length(public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=0,'conflicted moderator cannot see own target report');
select pg_temp.ok((public.fam_management_summary('7612b62c-9db4-46a8-8fb2-77be080e25d1')->>'open_message_reports')::int=0,'exact count excludes participants');
select pg_temp.invalid(format('select public.fam_dm_resolve_report(%L,%s)','7612b62c-9db4-46a8-8fb2-77be080e25d1',:queue_id));
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select public.fam_dm_resolve_report('7612b62c-9db4-46a8-8fb2-77be080e25d1',:queue_id);
select pg_temp.ok(jsonb_array_length(public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=0,'resolved queue');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000004';
select pg_temp.denied('select public.fam_dm_threads(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')');
select pg_temp.denied('select public.fam_dm_read(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'')');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000005';
select pg_temp.denied('select public.fam_dm_threads(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
insert into public.member_preferences(school_id,target_id,kind) values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','mute');
select pg_temp.ok(jsonb_array_length(public.fam_dm_threads('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=0,'muter sees no thread');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.denied('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''Muted by receiver'')');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
delete from public.member_preferences where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and target_id='20000000-0000-0000-0000-000000000001' and kind='mute';
insert into public.member_preferences(school_id,target_id,kind) values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','block');
select pg_temp.denied('select public.fam_dm_read(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'')');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.denied('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000002'',''Blocked by receiver'')');
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=0,'blocked historical unread hidden');
select pg_temp.ok(jsonb_array_length(public.fam_dm_threads('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=0,'blocked historical thread hidden');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
delete from public.member_preferences where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and target_id='20000000-0000-0000-0000-000000000001' and kind='block';
select count(public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','Rate test')) from generate_series(1,19);
select pg_temp.invalid('select public.fam_dm_send(''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000001'',''Rate limited'')');
reset role;
-- Account/membership deletion cascades inbox records and associated reports.
delete from public.memberships where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and user_id='20000000-0000-0000-0000-000000000001';
select pg_temp.ok(not exists(select 1 from fam_private.direct_messages),'messages cascade');
select pg_temp.ok(not exists(select 1 from fam_private.direct_message_reports),'reports cascade');
rollback;
