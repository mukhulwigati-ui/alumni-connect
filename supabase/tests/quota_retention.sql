\ir fixtures.sql

create function pg_temp.expect(value boolean, label text) returns void language plpgsql as $$
begin
  if value is distinct from true then raise exception '%', label; end if;
  raise notice 'PASS: %', label;
end;
$$;

select pg_temp.expect(fam_private.quota_level(200,400,0) = 1 and
  fam_private.quota_level(300,400,1) = 2 and fam_private.quota_level(340,400,2) = 3 and
  fam_private.quota_level(380,400,3) = 4 and fam_private.quota_level(372,400,4) = 4 and
  fam_private.quota_level(367,400,4) = 3, 'thresholds and hysteresis');

select pg_temp.expect(not has_function_privilege('anon','public.fam_quota_dashboard(uuid)','execute')
  and not has_table_privilege('authenticated','fam_private.quota_metrics','select'),
  'dashboard and raw measurements are private');
select pg_temp.expect(not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.proname in ('fam_ingest_quota','fam_claim_r2_cleanup','fam_reserve_r2')
    and p.prosecdef
), 'API wrappers execute with caller privileges');
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',false);
select pg_temp.expect(public.fam_quota_dashboard('7612b62c-9db4-46a8-8fb2-77be080e25d1')->'metrics' is not null
  and public.fam_quota_mode() = 1 and public.fam_media_quota_mode(false) = 4,
  'unmeasured egress holds the conservative floor and missing media telemetry fails closed');
select pg_temp.expect((select bool_and((m->>'measured')::boolean = false and m->>'used' is null and m->>'mode' is null)
  and count(*) = 2 from jsonb_array_elements(public.fam_quota_dashboard('7612b62c-9db4-46a8-8fb2-77be080e25d1')->'metrics') m
  where m->>'scope' = 'egress'), 'dashboard reports unmeasured egress as unknown, not zero');
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);
do $$
begin
  perform public.fam_quota_dashboard('7612b62c-9db4-46a8-8fb2-77be080e25d1');
  raise exception 'ordinary user can read the dashboard';
exception when insufficient_privilege then null;
end;
$$;
reset role;

-- App response observations are advisory, private, and rate-limited.
savepoint app_egress;
select pg_temp.expect(not has_function_privilege('anon','public.fam_report_app_egress(uuid,bigint,bigint,bigint)','execute')
  and not has_table_privilege('authenticated','fam_private.app_egress_daily','select')
  and not has_table_privilege('authenticated','fam_private.app_egress_reporters','select'),
  'raw bandwidth telemetry and reporter state are private');
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);
select pg_temp.expect(public.fam_report_app_egress('7612b62c-9db4-46a8-8fb2-77be080e25d1',1024,256,128),
  'approved member can report a valid aggregate');
select pg_temp.expect(not public.fam_report_app_egress('7612b62c-9db4-46a8-8fb2-77be080e25d1',1024,256,128),
  'repeated reports do not inflate aggregate');
do $$
begin
  perform public.fam_report_app_egress('7612b62c-9db4-46a8-8fb2-77be080e25d1',-1,0,0);
  raise exception 'negative report accepted';
exception when invalid_parameter_value then null;
end;
$$;
do $$
begin
  perform public.fam_report_app_egress('7612b62c-9db4-46a8-8fb2-77be080e25d1',256000000,256000000,0);
  raise exception 'oversize report accepted';
exception when invalid_parameter_value then null;
end;
$$;
do $$
begin
  perform fam_private.read_app_egress('7612b62c-9db4-46a8-8fb2-77be080e25d1');
  raise exception 'ordinary member can read aggregate';
exception when insufficient_privilege then null;
end;
$$;
do $$
begin
  perform fam_private.read_cleanup_health('7612b62c-9db4-46a8-8fb2-77be080e25d1');
  raise exception 'ordinary member can read cleanup health';
exception when insufficient_privilege then null;
end;
$$;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000004',false);
do $$
begin
  perform public.fam_report_app_egress('7612b62c-9db4-46a8-8fb2-77be080e25d1',1,0,0);
  raise exception 'pending member could write telemetry';
exception when insufficient_privilege then null;
end;
$$;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',false);
select pg_temp.expect((public.fam_quota_dashboard('7612b62c-9db4-46a8-8fb2-77be080e25d1')->'app_egress')
  @> '{"uncached_bytes":1024,"cached_bytes":256,"unclassified_bytes":128,"reports":1}'::jsonb,
  'admin can read correct aggregate');
select pg_temp.expect((public.fam_quota_dashboard('7612b62c-9db4-46a8-8fb2-77be080e25d1')->'cleanup_health') ?& array['mode','candidates','queued','verified_preview_at'], 'admin sees aggregate R2 retention health');
select pg_temp.expect(public.fam_quota_mode() = 1,
  'app estimate does not lower unmeasured official egress protection');
reset role;
rollback to savepoint app_egress;

update fam_private.quota_metrics set observed_at = now() - interval '1 hour' where metric = 'database_bytes';
set role authenticated;
select pg_temp.expect(public.fam_quota_mode() = 4 and (select count(*) from public.posts) = 0,
  'expired database observation enables maintenance and blocks direct reads');
do $$
begin
  insert into public.posts(school_id,body) values('7612b62c-9db4-46a8-8fb2-77be080e25d1','Blocked');
  raise exception 'quota allowed a direct write' using errcode = 'XX000';
exception when raise_exception then
  if sqlerrm <> 'Community quota limited' then raise; end if;
end;
$$;
reset role;
select fam_private.refresh_quota_guard();
select pg_temp.expect(fam_private.effective_quota('database') = 1,
  'a fresh database measurement restores access automatically');
savepoint media_states;
update fam_private.quota_metrics set used = 1, observed_at = now(), source = 'provider', mode = 0,
  reset_at = case when cadence = 'capacity' then null else now() + interval '1 day' end
where scope in ('media_read','media_write');
select pg_temp.expect(public.fam_media_quota_mode(false) = 1 and public.fam_media_quota_mode(true) = 1,
  'safe media stays below the manual photo threshold while egress is unmeasured');
-- A delayed Workers counter after UTC midnight must not hide safe photos.
savepoint daily_rollover;
update fam_private.quota_metrics set used=10, reserved_total=null, source='provider',
 mode=0, observed_at=now()-interval '90 minutes', reset_at=now()-interval '70 minutes'
 where metric='worker_requests';
select pg_temp.expect(public.fam_media_quota_mode(false) = 1 and public.fam_media_quota_mode(true) = 4,
 'temporary daily reset grace permits reads only');
update fam_private.quota_metrics set reserved_total=2001 where metric='r2_class_b';
select pg_temp.expect(public.fam_media_quota_mode(false) = 4, 'rollover grace caps extra R2 reservations');
update fam_private.quota_metrics set reserved_total=null, observed_at=now()-interval '4 hours' where metric='r2_class_b';
select pg_temp.expect(public.fam_media_quota_mode(false) = 4, 'R2 measurement must remain fresh');
update fam_private.quota_metrics set observed_at=now() where metric='r2_class_b';
update fam_private.quota_metrics set mode=4 where metric='worker_requests';
select pg_temp.expect(public.fam_media_quota_mode(false) = 4, 'previous high usage never receives grace');
update fam_private.quota_metrics set mode=0 where metric='worker_requests';
update fam_private.quota_guard set manual_mode=4;
select pg_temp.expect(public.fam_media_quota_mode(false) = 4, 'emergency manual restriction wins');
update fam_private.quota_guard set manual_mode=0;
update fam_private.quota_metrics set reset_at=now()-interval '3 hours', observed_at=now()-interval '3 hours 10 minutes' where metric='worker_requests';
select pg_temp.expect(public.fam_media_quota_mode(false) = 4, 'expired rollover grace fails closed');
rollback to daily_rollover;
update fam_private.quota_metrics set mode = 2 where metric = 'worker_requests';
select pg_temp.expect(public.fam_media_quota_mode(false) = 2 and public.fam_quota_mode() = 1,
  'high media usage pauses automatic photos without restricting the community');
update fam_private.quota_guard set manual_mode = 4;
select pg_temp.expect(public.fam_quota_mode() = 4 and public.fam_media_quota_mode(false) = 4,
  'manual emergency override wins over the floor');
update fam_private.quota_guard set manual_mode = 0;
select pg_temp.expect(public.fam_quota_mode() = 1, 'lifting the override restores access');
update fam_private.quota_metrics set mode = 0 where metric = 'worker_requests';
select pg_temp.expect(not has_function_privilege('anon','public.fam_set_media_quota_override(uuid,integer,text)','execute'),
  'anonymous cannot set a media override');
set role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',false);
do $$
begin
  perform public.fam_set_media_quota_override('7612b62c-9db4-46a8-8fb2-77be080e25d1',4,'Synthetic emergency');
  raise exception 'member changed the media override';
exception when insufficient_privilege then null;
end;
$$;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',false);
do $$
begin
  perform public.fam_set_media_quota_override('7612b62c-9db4-46a8-8fb2-77be080e25d1',4,'Synthetic emergency');
  raise exception 'a plain admin changed the account-wide media override';
exception when insufficient_privilege then null;
end;
$$;
reset role;
update public.fam_admins set management_role='super_admin'
 where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and user_id='20000000-0000-0000-0000-000000000003';
set role authenticated;
select public.fam_set_media_quota_override('7612b62c-9db4-46a8-8fb2-77be080e25d1',3,'Synthetic emergency');
select pg_temp.expect(public.fam_media_quota_mode(true) = 3 and public.fam_quota_mode() = 1,
  'FAM admin media restriction leaves community access at its measured mode');
select pg_temp.expect(not has_table_privilege('authenticated','fam_private.quota_media_override_audit','select'),
  'clients cannot read the internal media override audit');
reset role;
select pg_temp.expect((select count(*) from fam_private.quota_media_override_audit where mode=3 and
  actor_id='20000000-0000-0000-0000-000000000003' and expires_at > changed_at) = 1,
  'media restriction records its actor, expiry and reason');
update fam_private.quota_media_override set expires_at=now() - interval '1 minute' where singleton;
select pg_temp.expect(fam_private.effective_quota('media_write') = 1,
  'an expired manual media floor restores the measured mode automatically');
rollback to media_states;
savepoint egress_observations;
update fam_private.quota_metrics set used = 10, observed_at = now(),
  reset_at = now() + interval '1 day', source = 'provider', mode = 0
where scope = 'egress';
select pg_temp.expect(fam_private.effective_quota('database') = 0,
  'fresh egress observations below the operational ceiling restore normal mode');
update fam_private.quota_metrics set mode = 4 where metric = 'supabase_cached_egress';
select pg_temp.expect(fam_private.effective_quota('database') = 4, 'measured egress at the ceiling still blocks');
update fam_private.quota_metrics set observed_at = now() - interval '4 hours'
where metric = 'supabase_uncached_egress';
select pg_temp.expect(fam_private.effective_quota('database') = 4,
  'stale egress observations fail closed after measurements have been configured');
rollback to egress_observations;

insert into public.posts(id, school_id, author_id, body, created_at, photo_attached)
select ('30100000-0000-0000-0000-00000000000' || n)::uuid,
  '7612b62c-9db4-46a8-8fb2-77be080e25d1', '20000000-0000-0000-0000-000000000001',
  case when n in (2,3) then '[UMKM FAM] regression' else 'regression' end,
  now() - (case when n = 3 then 61 else 31 end) * interval '1 day', true
from generate_series(1,4) n;
insert into public.fam_reports(school_id,post_id,reporter_id,reason) values
  ('7612b62c-9db4-46a8-8fb2-77be080e25d1', '30100000-0000-0000-0000-000000000004',
   '20000000-0000-0000-0000-000000000002', 'Pending report');
select pg_temp.expect(fam_private.scan_r2_retention() = 2, 'regular and UMKM age limits exclude unresolved reports');
select pg_temp.expect(fam_private.retire_r2_posts() = 0, 'dry-run preserves eligible posts');
update fam_private.r2_retention_candidates set discovered_at = now() - interval '2 days';
-- A report may be lodged between discovery and final retention.
insert into public.fam_reports(school_id,post_id,reporter_id,reason) values
  ('7612b62c-9db4-46a8-8fb2-77be080e25d1', '30100000-0000-0000-0000-000000000003',
   '20000000-0000-0000-0000-000000000002', 'New report');
update fam_private.r2_cleanup_settings set mode = 'live';
select pg_temp.expect(fam_private.retire_r2_posts() = 1, 'live selection revalidates unresolved reports');
select pg_temp.expect((select count(*) = 1 from fam_private.r2_cleanup_queue where
  post_id = '30100000-0000-0000-0000-000000000001' and eligible_at > now()),
  'post and durable queue update together, with upload grace period');
delete from public.posts where id = '30000000-0000-0000-0000-000000000001';
select pg_temp.expect(exists (select 1 from fam_private.r2_cleanup_queue where
  post_id = '30000000-0000-0000-0000-000000000001'), 'manual deletion queues interrupted uploads');

insert into vault.decrypted_secrets values ('fam_r2_cleanup_secret', 'synthetic-test-secret-32-characters');
insert into fam_private.r2_cleanup_batches(id,action,post_ids) values
  ('40000000-0000-0000-0000-000000000001','delete',array['30100000-0000-0000-0000-000000000001'::uuid]),
  ('40000000-0000-0000-0000-000000000002','delete',array['30100000-0000-0000-0000-000000000003'::uuid]);
create function pg_temp.proof(uuid) returns text language sql as $$
  select encode(extensions.hmac(convert_to('fam-r2-claim-v2' || chr(10) || $1::text, 'UTF8'),
    convert_to('synthetic-test-secret-32-characters', 'UTF8'), 'sha256'),'hex');
$$;
select pg_temp.expect(not public.fam_claim_r2_cleanup('40000000-0000-0000-0000-000000000001',repeat('0',64)),
  'incorrect claim proof denied');
select pg_temp.expect(public.fam_claim_r2_cleanup('40000000-0000-0000-0000-000000000001',
  pg_temp.proof('40000000-0000-0000-0000-000000000001')), 'signed claim allowed');
select pg_temp.expect(not public.fam_claim_r2_cleanup('40000000-0000-0000-0000-000000000001',
  pg_temp.proof('40000000-0000-0000-0000-000000000001')), 'signed claim is one-use');
select pg_temp.expect(not public.fam_claim_r2_cleanup('40000000-0000-0000-0000-000000000002',
  pg_temp.proof('40000000-0000-0000-0000-000000000002')), 'cannot claim deletion for a live post');
