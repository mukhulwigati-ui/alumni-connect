insert into public.schools(id, name) values ('10000000-0000-0000-0000-000000000002', 'Other school');
insert into auth.users(id)
select ('20000000-0000-0000-0000-00000000000' || n)::uuid from generate_series(1, 5) n;
insert into public.memberships(school_id, user_id, display_name, status)
select '7612b62c-9db4-46a8-8fb2-77be080e25d1', id, 'Test Alumni ' || right(id::text, 1),
       case when right(id::text, 1) = '4' then 'pending' else 'approved' end
from auth.users where right(id::text, 1) <> '5';
insert into public.memberships(school_id, user_id, display_name, status)
values ('10000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000005', 'Other Alumni', 'approved');
insert into public.fam_admins(school_id, user_id)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1', '20000000-0000-0000-0000-000000000003');
insert into public.posts(id, school_id, author_id, body, poll_options, poll_closes_at)
values ('30000000-0000-0000-0000-000000000001','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001',
  'Mari memilih #Jepara #JEPARA #Alumni', array['Sabtu','Minggu'], now() + interval '1 day');
insert into public.posts(id, school_id, author_id, body, created_at)
values
 ('30000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000005','Other #Jepara',now()),
 ('30000000-0000-0000-0000-000000000003','7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000001','Lama #Jepara',now() - interval '10 days');
insert into storage.objects(bucket_id, name) values ('fam-avatars', '20000000-0000-0000-0000-000000000001/avatar');
grant select on storage.objects to authenticated;
insert into public.push_devices(token, user_id) values ('dummy-device-token', '20000000-0000-0000-0000-000000000001');
insert into vault.decrypted_secrets values ('push_webhook_secret', 'dummy-not-a-real-secret');

