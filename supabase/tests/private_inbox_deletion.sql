begin;
\ir fixtures.sql
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin if passed is distinct from true then raise exception 'FAIL: %',description; end if; end; $$;
create function pg_temp.denied(statement text) returns void language plpgsql as $$
begin execute statement; raise exception 'unexpected success'; exception when insufficient_privilege then null; end; $$;
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.fam_terms_receipt('7612b62c-9db4-46a8-8fb2-77be080e25d1','2026-12-26',true),'accept terms');
select public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','sender hidden') as sender_hidden \gset
select public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','recipient hidden') as recipient_hidden \gset
select public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','withdraw me') as withdrawn \gset
select public.fam_dm_send('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','reported content') as report_mid \gset
select public.fam_dm_delete('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:sender_hidden,false);
select public.fam_dm_delete('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:sender_hidden,false);
select pg_temp.ok(jsonb_array_length(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002'))=3,'sender deletion only hides own row');
select pg_temp.ok(public.fam_dm_removed('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',array[:sender_hidden]::bigint[])->0->>'hidden'='true','sender reconciliation');
select pg_temp.denied(format('select public.fam_dm_delete(%L,%L,%s,true)','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000003',:withdrawn));

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=4,'sender hide does not affect recipient unread');
select pg_temp.ok(jsonb_array_length(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001'))=4,'recipient still sees sender-hidden row');
select pg_temp.ok(jsonb_array_length(public.fam_dm_removed('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',array[:sender_hidden]::bigint[]))=0,'cannot infer other participant hiding');
select pg_temp.denied(format('select public.fam_dm_delete(%L,%L,%s,true)','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',:withdrawn));
select public.fam_dm_delete('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',:recipient_hidden,false);
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=3,'hidden incoming not unread');
select public.fam_dm_report('7612b62c-9db4-46a8-8fb2-77be080e25d1',:report_mid,'Synthetic report reason');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.ok(exists(select 1 from jsonb_array_elements(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002')) v where v->>'body'='recipient hidden'),'sender sees recipient-hidden message');
select public.fam_dm_delete('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:withdrawn,true);
select public.fam_dm_delete('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:withdrawn,true);
select public.fam_dm_delete('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:report_mid,true);
select pg_temp.ok(not exists(select 1 from jsonb_array_elements(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002')) v where v->>'body' in ('withdraw me','reported content')),'sender never receives original withdrawn bodies');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok(public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1')=1,'withdrawn not unread');
select pg_temp.ok((public.fam_dm_threads('7612b62c-9db4-46a8-8fb2-77be080e25d1')->0->>'unread')::int=1,'thread unread also updated');
select pg_temp.ok((select count(*) from jsonb_array_elements(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001')) v where v->>'body'='Pesan telah dihapus' and v->>'deleted_for_all'='true')=2,'recipient sees tombstones even old clients');
select pg_temp.ok(public.fam_dm_removed('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',array[:withdrawn]::bigint[])->0->>'deleted_for_all'='true','older cache receives deletion marker');
select pg_temp.denied(format('select public.fam_dm_report(%L,%s,%L)','7612b62c-9db4-46a8-8fb2-77be080e25d1',:withdrawn,'Already withdrawn'));
select public.fam_dm_delete('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',:withdrawn,false);
select pg_temp.ok(jsonb_array_length(public.fam_dm_read('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001'))=2,'recipient hides tombstone only for self');

set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.denied(format('select public.fam_dm_delete(%L,%L,%s,false)','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',:withdrawn));
select pg_temp.ok(jsonb_array_length(public.fam_dm_removed('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',array[:withdrawn]::bigint[]))=0,'admin receives no unrelated deletion status');
select pg_temp.ok(public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1')->0->>'body'='reported content','already reported evidence preserved');
select pg_temp.denied('select * from fam_private.direct_messages');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000005';
select pg_temp.denied(format('select public.fam_dm_delete(%L,%L,%s,false)','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',:withdrawn));
reset role;
set local role anon;
select pg_temp.denied(format('select public.fam_dm_delete(%L,%L,%s,true)','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002',:withdrawn));
reset role;
select pg_temp.ok((select body='Pesan telah dihapus' from fam_private.direct_messages where id=:withdrawn),'unreported original redacted in database');
select pg_temp.ok((select count(*) from fam_private.direct_messages)=4,'rate-limit and report rows preserved');
rollback;
