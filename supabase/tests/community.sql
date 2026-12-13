begin;
create function pg_temp.ok(passed boolean, description text) returns void language plpgsql as $$
begin
  if passed is distinct from true then raise exception 'FAIL: %', description; end if;
  raise notice 'PASS: %', description;
end;
$$;
create function pg_temp.denied(statement text, description text, expected text default '42501')
returns void language plpgsql as $$
begin
  execute statement;
  raise exception 'FAIL: % (unexpected success)', description;
exception when others then
  if sqlstate <> expected then raise; end if;
  raise notice 'PASS: %', description;
end;
$$;

\ir fixtures.sql

savepoint application_notice;
insert into auth.users(id) values ('20000000-0000-0000-0000-000000000006');
insert into public.fam_admins(school_id,user_id) values
  ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000004'),
  ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000005');
insert into public.push_devices(user_id,token) values
  ('20000000-0000-0000-0000-000000000003','fixture-fam-admin'),
  ('20000000-0000-0000-0000-000000000004','fixture-pending-admin'),
  ('20000000-0000-0000-0000-000000000005','fixture-other-admin');
set local role authenticated;
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000006';
insert into public.memberships(school_id,user_id,display_name)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1',auth.uid(),'Applicant Test');
select pg_temp.ok((select count(*) from public.fam_application_notifications)=0,
  'the applicant cannot read the admin notification');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
select pg_temp.ok((select count(*) from public.fam_application_notifications)=0,
  'another school admin cannot read the notice');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000003';
select pg_temp.ok((select count(*) from public.fam_application_notifications
  where applicant_name='Applicant Test' and read_at is null and resolved_at is null)=1,
  'approved school admin receives one unread application notice');
select pg_temp.denied($$update public.fam_application_notifications set applicant_name='tampered'$$,
  'admins cannot modify notification details');
update public.fam_application_notifications set read_at=now();
select pg_temp.ok((select count(*) from public.fam_application_notifications where read_at is not null)=1,
  'recipient can mark their notice read');
select public.fam_decide('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000006','approved');
select pg_temp.ok((select count(*) from public.fam_application_notifications where resolved_at is null)=0,
  'approval clears the actionable application notice');
reset role;
select pg_temp.ok((select jsonb_agg(body) from net.requests) = '[{"token":"fixture-fam-admin"}]'::jsonb,
  'only the approved same-school admin device gets a generic push');
rollback to savepoint application_notice;
release savepoint application_notice;

set local role anon;
select pg_temp.denied('select * from public.posts', 'anonymous cannot read posts');
select pg_temp.denied('select public.fam_dashboard(null)', 'anonymous cannot call admin dashboard');
select pg_temp.denied('select public.is_approved_member(null)', 'anonymous cannot call membership RPC');
reset role;
set local role authenticated;
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
select pg_temp.ok((select count(*) from public.posts) = 0, 'pending members cannot read the feed');
select pg_temp.ok((select count(*) from public.fam_announcements) = 0, 'pending members cannot read announcements');
select pg_temp.denied('update public.memberships set status = ''approved''', 'pending members cannot self-approve');
select pg_temp.denied('select public.fam_dashboard(''7612b62c-9db4-46a8-8fb2-77be080e25d1'')', 'pending members cannot call admin dashboard');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select count(*) from public.posts) = 2, 'approved members see only their school');
select pg_temp.ok((select count(*) from storage.objects) = 1, 'approved members can read visible alumni avatars');
select pg_temp.ok((select total from public.fam_trending('7612b62c-9db4-46a8-8fb2-77be080e25d1') where tag='jepara') = 1,
  'hashtags normalize, deduplicate, scope by school, and expire');
select pg_temp.denied($$insert into public.posts(school_id,body,original_post_id) values
  ('7612b62c-9db4-46a8-8fb2-77be080e25d1','Cross-school quote','30000000-0000-0000-0000-000000000002')$$,
  'cannot quote another school', '23514');
insert into public.posts(school_id, body, original_post_id, is_repost)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','','30000000-0000-0000-0000-000000000001',true);
select pg_temp.denied($$insert into public.posts(school_id,body,original_post_id,is_repost) values
  ('7612b62c-9db4-46a8-8fb2-77be080e25d1','','30000000-0000-0000-0000-000000000001',true)$$,
  'cannot repost the same original twice', '23505');
insert into public.posts(school_id, body, original_post_id)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','My quote','30000000-0000-0000-0000-000000000001');
select pg_temp.ok((select count(*) from public.posts where original_post_id='30000000-0000-0000-0000-000000000001') = 2,
  'quotes and reposts appear in feed');
insert into public.posts(school_id, body)
select school_id, 'Hai @' || mention_handle || '!' from public.memberships
where user_id='20000000-0000-0000-0000-000000000001';
select pg_temp.ok((select count(*) from public.alumni_mentions)=0, 'mention sender cannot read another inbox');
insert into public.post_comments(post_id,body) values ('30000000-0000-0000-0000-000000000001','Halo, saya akan datang');
insert into public.post_likes(post_id) values ('30000000-0000-0000-0000-000000000001');
insert into public.post_bookmarks(post_id) values ('30000000-0000-0000-0000-000000000001');
select pg_temp.ok((select comments = 1 and likes = 1 and liked and bookmarked from public.fam_post_metrics(
  array['30000000-0000-0000-0000-000000000001']::uuid[])), 'feed metrics respect each viewer and aggregate correctly');
insert into public.post_poll_votes(post_id, choice) values ('30000000-0000-0000-0000-000000000001',1);
select pg_temp.denied($$insert into public.post_poll_votes(post_id,choice) values ('30000000-0000-0000-0000-000000000001',2)$$,
  'one vote per alumnus', '23505');
select pg_temp.denied('select * from public.post_poll_votes', 'direct vote identities are private');
select pg_temp.ok((select total = 1 and selected from public.fam_poll_results(array['30000000-0000-0000-0000-000000000001']::uuid[])),
  'poll results show counts and viewer choice');
select pg_temp.ok((select view_count from public.fam_record_post_views(array['30000000-0000-0000-0000-000000000001']::uuid[]))=1, 'first visible impression increments');
select pg_temp.ok((select view_count from public.fam_record_post_views(array['30000000-0000-0000-0000-000000000001']::uuid[]))=1, 'same-day views are deduplicated');
select pg_temp.ok(not exists(select 1 from public.fam_record_post_views(array['30000000-0000-0000-0000-000000000002']::uuid[])), 'cross-school views are ignored');
select pg_temp.denied($$insert into public.fam_announcements(school_id,title,body) values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','Fake','Fake')$$, 'ordinary member cannot publish official announcement');
select pg_temp.denied($$insert into public.alumni_events(school_id,title,body,location,starts_at) values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','Fake','Fake','City',now())$$, 'ordinary member cannot publish an event');
select pg_temp.denied($$select public.fam_manage_post('30000000-0000-0000-0000-000000000001','delete')$$, 'ordinary member cannot delete another post');
select pg_temp.denied($$select public.fam_report_post('30000000-0000-0000-0000-000000000002','Out of school')$$, 'ordinary member cannot report another school');
select public.fam_report_post('30000000-0000-0000-0000-000000000001','Test report');

set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
update public.memberships set gender='male', whatsapp_number='+12025550101'
where user_id='20000000-0000-0000-0000-000000000001';
select pg_temp.denied($$update public.memberships set whatsapp_number='0812bad'
  where user_id='20000000-0000-0000-0000-000000000001'$$, 'profile stores only canonical WhatsApp numbers', '23514');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select gender='male' and whatsapp_number='+12025550101'
  from public.memberships where user_id='20000000-0000-0000-0000-000000000001'), 'verified school peer can open shared profile contact');
with changed as (update public.memberships set whatsapp_number=null
  where user_id='20000000-0000-0000-0000-000000000001' returning 1)
select pg_temp.ok((select count(*) from changed)=0, 'only the profile owner can change contact details');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
select pg_temp.ok(not exists(select 1 from public.memberships where whatsapp_number='+12025550101'),
  'pending accounts cannot see shared profile contacts');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
select pg_temp.ok(not exists(select 1 from public.memberships where whatsapp_number='+12025550101'),
  'another school cannot see shared profile contacts');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
select pg_temp.ok((select count(*) from public.alumni_mentions) = 1, 'recipient receives mention in private inbox');
select pg_temp.ok((select count(*) from public.reply_notifications) = 1, 'post author receives comment notification');
insert into public.post_comments(post_id,parent_id,body)
select post_id,id,'Balasan bertingkat' from public.post_comments where parent_id is null;
select pg_temp.ok((select count(*) from public.post_comments where parent_id is not null)=1, 'threaded replies still work');
select pg_temp.ok((select view_count from public.fam_record_post_views(array['30000000-0000-0000-0000-000000000001']::uuid[]))=1, 'author does not inflate own views');
insert into public.member_preferences(school_id,target_id,kind)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','mute');
select pg_temp.ok((select count(*) from public.post_comments)=1, 'mute hides the muted actor comments');
select pg_temp.ok((select count(*) from public.alumni_mentions)=0, 'mute hides mention inbox activity');
select pg_temp.ok((select count(*) from public.reply_notifications)=0, 'mute hides reply inbox activity');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select count(*) from public.posts where author_id='20000000-0000-0000-0000-000000000001')=2,
  'mute leaves the other alumni feed unchanged');
insert into public.post_comments(post_id,body) values ('30000000-0000-0000-0000-000000000001','This should not notify the muted recipient');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
insert into public.member_preferences(school_id,target_id,kind)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000002','block');
select pg_temp.ok((select count(*) from public.fam_member_preferences('7612b62c-9db4-46a8-8fb2-77be080e25d1'))=2, 'owner can manage private blocks and mutes');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select count(*) from public.posts where author_id='20000000-0000-0000-0000-000000000001')=0, 'block hides posts in both directions');
select pg_temp.ok((select count(*) from storage.objects)=0, 'block hides avatars');
select pg_temp.ok(not exists(select 1 from public.memberships where whatsapp_number='+12025550101'),
  'block hides shared profile contacts');
select pg_temp.ok((select count(*) from public.member_preferences)=0, 'other account cannot list private preferences');
select pg_temp.denied($$insert into public.post_comments(post_id,body) values ('30000000-0000-0000-0000-000000000001','Blocked reply')$$, 'block prevents direct replies');
select pg_temp.ok(not exists(select 1 from public.fam_poll_results(array['30000000-0000-0000-0000-000000000001']::uuid[])), 'hidden poll results inaccessible');
select pg_temp.ok(not exists(select 1 from public.fam_record_post_views(array['30000000-0000-0000-0000-000000000001']::uuid[])), 'hidden posts cannot be recorded as viewed');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
delete from public.member_preferences where kind='block';
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
select pg_temp.ok((select count(*) from public.posts where author_id='20000000-0000-0000-0000-000000000001')=2, 'unblocking restores posts');

set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000003';
select pg_temp.ok(public.fam_is_admin('7612b62c-9db4-46a8-8fb2-77be080e25d1'), 'approved scoped admin role');
select pg_temp.denied($$select public.fam_dashboard('10000000-0000-0000-0000-000000000002')$$, 'admin cannot query another school dashboard');
insert into public.fam_announcements(school_id,title,body)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','Pengumuman','Resmi dari FAM');
insert into public.alumni_events(school_id,title,body,location,starts_at,ends_at)
values ('7612b62c-9db4-46a8-8fb2-77be080e25d1','Reuni','Acara tahunan','Jepara',now() + interval '1 day',now() + interval '2 days');
select pg_temp.denied($$insert into public.alumni_events(school_id,title,body,location,starts_at,ends_at) values
  ('7612b62c-9db4-46a8-8fb2-77be080e25d1','Bad range','Test','Jepara',now(),now())$$, 'invalid event times rejected', '23514');
select pg_temp.ok((public.fam_dashboard('7612b62c-9db4-46a8-8fb2-77be080e25d1') @>
  '{"approved":3,"pending":1,"upcoming_events":1,"announcements":1,"open_reports":1}'), 'admin statistics include scoped membership, reports, and activities');
select public.fam_decide('7612b62c-9db4-46a8-8fb2-77be080e25d1','20000000-0000-0000-0000-000000000004','approved');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
select pg_temp.ok((select count(*) from public.fam_announcements)=1 and (select count(*) from public.alumni_events)=1,
  'approval immediately unlocks announcements and agenda');
select pg_temp.ok((select count(*) from public.memberships where status='approved')=4, 'alumni automatically share the community upon approval');
with changed as (update public.fam_announcements set title = 'Unauthorized edit' returning 1)
select pg_temp.ok((select count(*) from changed)=0,
  'ordinary member cannot edit official announcements');

set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000003';
select public.fam_manage_post('30000000-0000-0000-0000-000000000001','delete');
select pg_temp.ok((select count(*) from public.posts where body='My quote' and original_post_id is null)=1, 'quote survives removal of source');
reset role;
select pg_temp.ok((select count(*) from public.fam_post_audit where action='delete')=1, 'moderation writes exactly one audit record');
select pg_temp.ok((select count(*) from public.fam_admin_audit)=1, 'approval writes an audit record');
select pg_temp.ok((select count(*) from net.requests)=2, 'reply and mention enqueue push; muted reply is suppressed');
rollback;
