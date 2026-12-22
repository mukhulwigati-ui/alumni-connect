begin;
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin
  if passed is distinct from true then raise exception 'FAIL: %', description; end if;
  raise notice 'PASS: %', description;
end;
$$;
insert into auth.users (id,email,email_confirmed_at) values
('40000000-0000-0000-0000-000000000001','confirmed@example.invalid',now()),
('40000000-0000-0000-0000-000000000002','unconfirmed@example.invalid',null),
('40000000-0000-0000-0000-000000000003','review@example.invalid',now()),
('40000000-0000-0000-0000-000000000004','outside@example.invalid',now()),
('40000000-0000-0000-0000-000000000005','existing@example.invalid',now());
insert into public.fam_alumni_import_20261222(source_row,email,display_name,nickname,gender,cohort_number,state) values
(2,'confirmed@example.invalid','Synthetic Alumni','Synthetic','female',12,'ready'),
(3,'unconfirmed@example.invalid','Unconfirmed Alumni',null,'male',13,'ready'),
(4,'review@example.invalid','Review Alumni',null,'female',14,'review'),
(5,'existing@example.invalid','Imported Name','Imported','male',20,'ready');
insert into public.memberships(school_id,user_id,display_name,status) values
('7612b62c-9db4-46a8-8fb2-77be080e25d1','40000000-0000-0000-0000-000000000005','Existing Profile','approved');
select pg_temp.ok(not has_function_privilege('anon','public.fam_claim_imported_alumni()','execute'), 'anonymous cannot claim');
select pg_temp.ok(not has_table_privilege('authenticated','public.fam_alumni_import_20261222','select'), 'authenticated users cannot read imported emails');
set local role authenticated;
set local request.jwt.claim.sub = '40000000-0000-0000-0000-000000000002';
select pg_temp.ok(not public.fam_claim_imported_alumni(), 'unconfirmed email cannot claim');
set local request.jwt.claim.sub = '40000000-0000-0000-0000-000000000003';
select pg_temp.ok(not public.fam_claim_imported_alumni(), 'review entry cannot claim');
set local request.jwt.claim.sub = '40000000-0000-0000-0000-000000000004';
select pg_temp.ok(not public.fam_claim_imported_alumni(), 'unlisted email cannot claim');
set local request.jwt.claim.sub = '40000000-0000-0000-0000-000000000005';
select pg_temp.ok(not public.fam_claim_imported_alumni(), 'existing membership not overwritten');
select pg_temp.ok(exists(select 1 from public.memberships where user_id=auth.uid() and display_name='Existing Profile'), 'existing profile remains intact');
set local request.jwt.claim.sub = '40000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.fam_claim_imported_alumni(), 'verified email claims matching roster');
select pg_temp.ok(exists(select 1 from public.memberships where user_id=auth.uid() and status='approved' and display_name='Synthetic Alumni' and nickname='Synthetic' and gender='female' and cohort_number=12), 'claim loads imported profile fields');
select pg_temp.ok(not public.fam_claim_imported_alumni(), 'claim is idempotent');
reset role;
select pg_temp.ok((select count(*) from public.fam_alumni_import_20261222 where state='created')=1, 'exactly one fixture claimed');
rollback;
