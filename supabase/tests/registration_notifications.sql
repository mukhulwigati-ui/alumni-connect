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

-- Two authorized recipients, plus a moderator and an unrelated approved member.
update public.fam_admins set management_role='super_admin'
 where user_id='20000000-0000-0000-0000-000000000003';
insert into public.fam_admins(school_id,user_id,management_role) values
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','admin'),
 ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','moderator'),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000005','admin');
insert into public.push_devices(token,user_id) values
 ('super-test-device','20000000-0000-0000-0000-000000000003'),
 ('moderator-test-device','20000000-0000-0000-0000-000000000002');
insert into auth.users(id) values ('20000000-0000-0000-0000-000000000006');
select pg_temp.ok((select count(*) from public.fam_registration_notifications)=0,'no alerts for operator fixture imports');
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000006';
insert into public.memberships(school_id,user_id,display_name)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000006','Synthetic New Applicant');
select pg_temp.ok((select count(id) from public.fam_registration_notifications)=0,'applicant cannot view registration alerts');
select pg_temp.denied('insert into public.fam_registration_notifications(school_id,applicant_id,recipient_id,registration_status) values (''7612b62c-9db4-46a8-8fb2-77be080e25d1'',''20000000-0000-0000-0000-000000000006'',''20000000-0000-0000-0000-000000000003'',''pending'')','applicant cannot forge notifications');
reset role;
select pg_temp.ok((select count(*) from public.fam_registration_notifications)=2,'one alert per qualifying admin');
select pg_temp.ok((select count(*) from net.requests where body->>'token' in ('dummy-device-token','super-test-device'))=2,'generic push enqueued only to two authorized admins');
select pg_temp.ok(not exists(select 1 from net.requests where body->>'token'='moderator-test-device'),'no push to moderator');
select pg_temp.ok(not exists(select 1 from net.requests where body ? 'applicant_id' or body ? 'display_name'),'push includes no applicant data');

set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.ok((select count(id) from public.fam_registration_notifications)=1,'admin sees own event');
select pg_temp.denied('select applicant_id from public.fam_registration_notifications','admin feed cannot read applicant IDs');
update public.fam_registration_notifications set read_at=now() where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1';
select pg_temp.ok((select count(id) from public.fam_registration_notifications where read_at is not null)=1,'admin marks only own alert read');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000003';
select pg_temp.ok((select count(id) from public.fam_registration_notifications where read_at is null)=1,'super admin has independent unread event');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select count(id) from public.fam_registration_notifications)=0,'moderator cannot view registration alerts');
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000005';
select pg_temp.ok((select count(id) from public.fam_registration_notifications)=0,'other-school admin cannot view registration alerts');
reset role;
update public.fam_admins set management_role='moderator' where user_id='20000000-0000-0000-0000-000000000001';
update public.memberships set status='approved' where user_id='20000000-0000-0000-0000-000000000006';
select pg_temp.ok((select count(*) from public.fam_registration_notifications)=2,'approval update does not duplicate events');
set local role authenticated;
set local request.jwt.claim.sub='20000000-0000-0000-0000-000000000001';
select pg_temp.ok((select count(id) from public.fam_registration_notifications)=0,'demoted admin immediately loses access');
reset role;
set local role anon;
select pg_temp.denied('select id from public.fam_registration_notifications','anon cannot read events');
reset role;
rollback;
