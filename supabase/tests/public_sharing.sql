begin;
\ir fixtures.sql
create function pg_temp.verify(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'FAIL: %', label; end if;
  raise notice 'PASS: %', label;
end;
$$;
update public.memberships set mention_handle='fixtureaudit' where
 school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and user_id='20000000-0000-0000-0000-000000000001';
select set_config('test.status',(select status_id::text from public.posts where id='30000000-0000-0000-0000-000000000001'),true);
select pg_temp.verify(not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.prosecdef and p.proname in
  ('fam_public_post','fam_public_sitemap','fam_public_status','fam_public_status_sitemap','fam_reserve_public_photo','fam_public_story')),
  'exposed Smart Sharing RPCs use invoker rights');
-- Signs like the Worker does and installs the header the way PostgREST would.
create function pg_temp.as_worker(fn text, args text, age integer default 0,
    secret text default 'synthetic-quota-key-32-characters') returns void
language plpgsql security definer as $$
declare stamp bigint := floor(extract(epoch from now()))::bigint - age;
begin
  perform set_config('request.headers', jsonb_build_object('x-fam-worker-proof',
    stamp || '.' || encode(extensions.hmac(convert_to(concat_ws(chr(10),'fam-public-rpc-v1',fn,args,stamp),'UTF8'),
      convert_to(secret,'UTF8'),'sha256'),'hex'))::text, true);
end $$;
create function pg_temp.story(post_id uuid, status text) returns setof jsonb language plpgsql as $$
begin
  perform pg_temp.as_worker('fam_public_story', coalesce(post_id::text,'') || '|' || coalesce(status,''));
  return query select to_jsonb(r) from public.fam_public_story(post_id, status) r;
end $$;
create function pg_temp.status_sitemap() returns bigint language plpgsql as $$
begin
  perform pg_temp.as_worker('fam_public_status_sitemap', '');
  return (select count(*) from public.fam_public_status_sitemap());
end $$;
create function pg_temp.denied(statement text) returns boolean language plpgsql as $$
begin
  execute statement;
  return false;
exception when insufficient_privilege then return true;
end $$;
select fam_private.save_quota_metric('database_bytes', 1, now(), now() + interval '1 day', 'provider');
select fam_private.save_quota_metric('worker_requests', 1, now(), now() + interval '1 day', 'provider');
select fam_private.save_quota_metric('r2_storage_bytes', 1, now(), null, 'provider');
select fam_private.save_quota_metric('r2_class_a', 1, now(), now() + interval '1 month', 'estimate');
select fam_private.save_quota_metric('r2_class_b', 1, now(), now() + interval '1 month', 'estimate');
insert into vault.decrypted_secrets values ('fam_r2_quota_secret','synthetic-quota-key-32-characters');

select pg_temp.verify(not has_table_privilege('anon', 'public.posts', 'SELECT')
  and not has_table_privilege('anon', 'public.post_comments', 'SELECT')
  and not has_table_privilege('anon', 'public.memberships', 'SELECT')
  and not has_table_privilege('anon', 'public.post_bookmarks', 'SELECT')
  and not has_table_privilege('anon', 'public.reply_notifications', 'SELECT')
  and not has_table_privilege('anon', 'fam_private.shareable_posts', 'SELECT'),
  'underlying tables and private projection stay unavailable');
select pg_temp.verify(not exists(select 1 from public.fam_public_sitemap()),
  'legacy posts are private by default');
select pg_temp.verify(not exists(select 1 from public.fam_public_status(current_setting('test.status'))), 'numeric lookup respects default privacy');
set local role anon;
select pg_temp.verify(not exists(select 1 from pg_temp.story('30000000-0000-0000-0000-000000000001',null)), 'new projection hides private posts');
reset role;

set local role authenticated;
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
with result as (
  update public.posts set is_public=true where id='30000000-0000-0000-0000-000000000001' returning id
) select pg_temp.verify(not exists(select 1 from result), 'peer cannot publish another member post');
set local request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
update public.posts set is_public=true, photo_attached=true where id='30000000-0000-0000-0000-000000000001';
reset role;
set local request.jwt.claim.sub = '';
select pg_temp.verify((select to_jsonb(p) ?& array['id','body','created_at','photo_attached']
  and not to_jsonb(p) ?| array['author_id','school_id','membership','comments','poll_options']
  from public.fam_public_post('30000000-0000-0000-0000-000000000001') p), 'public RPC only returns the permitted fields');
select pg_temp.verify((select count(*) from public.fam_public_sitemap())=1, 'sitemap contains only the opted-in post');
select pg_temp.verify((select mention_handle from public.fam_public_status(current_setting('test.status')))='fixtureaudit',
  'numeric lookup retains public route and handle');
select pg_temp.verify(not exists(select 1 from public.fam_public_status('9223372036854775808')), 'overflow-safe numeric lookup');
set local role anon;
select pg_temp.verify((select p ?& array['likes','replies','reposts','views']
  and not p ?| array['author_id','school_id','comments','email','poll_options']
  from pg_temp.story(null,current_setting('test.status')) p), 'public story exposes counts only');
select pg_temp.verify(not exists(select 1 from pg_temp.story(null,'9223372036854775808'))
  and not exists(select 1 from pg_temp.story(null,null))
  and not exists(select 1 from pg_temp.story('30000000-0000-0000-0000-000000000001',current_setting('test.status'))),
  'invalid or ambiguous selectors return no rows');
select pg_temp.verify(pg_temp.status_sitemap()=1, 'numeric sitemap contains only opted-in post');

-- Direct Data API access, without the Worker.
select set_config('request.headers', '', true);
select pg_temp.verify(pg_temp.denied(format('select * from public.fam_public_story(null,%L)', current_setting('test.status'))), 'anon story without proof is denied');
select pg_temp.verify(pg_temp.denied('select * from public.fam_public_status_sitemap()'), 'anon sitemap without proof is denied');
select pg_temp.verify(pg_temp.denied($q$select public.fam_card_jpeg('30000000-0000-0000-0000-000000000001')$q$), 'anon card JPEG without proof is denied');
select pg_temp.verify(pg_temp.denied('select public.fam_photo_preview_id(1000000000)'), 'anon preview lookup without proof is denied');
select pg_temp.verify(pg_temp.denied($q$select * from public.fam_public_post('30000000-0000-0000-0000-000000000001')$q$), 'anon fam_public_post is revoked');
select pg_temp.verify(pg_temp.denied('select * from public.fam_public_sitemap()'), 'anon fam_public_sitemap is revoked');
select pg_temp.verify(pg_temp.denied($q$select * from public.fam_public_status('1000000000')$q$), 'anon fam_public_status is revoked');
select set_config('request.headers', '{"x-fam-worker-proof":"garbage"}', true);
select pg_temp.verify(pg_temp.denied('select * from public.fam_public_status_sitemap()'), 'malformed proof is denied');
select pg_temp.as_worker('fam_public_status_sitemap', '', 120);
select pg_temp.verify(pg_temp.denied('select * from public.fam_public_status_sitemap()'), 'expired proof is denied');
select pg_temp.as_worker('fam_public_status_sitemap', '', -120);
select pg_temp.verify(pg_temp.denied('select * from public.fam_public_status_sitemap()'), 'future proof is denied');
select pg_temp.as_worker('fam_public_status_sitemap', '', 0, 'a-different-secret-of-32-characters');
select pg_temp.verify(pg_temp.denied('select * from public.fam_public_status_sitemap()'), 'proof from another secret is denied');
select pg_temp.as_worker('fam_public_status_sitemap', '');
select pg_temp.verify(pg_temp.denied(format('select * from public.fam_public_story(null,%L)', current_setting('test.status'))), 'proof cannot be replayed on another function');
select pg_temp.as_worker('fam_public_story', '|999');
select pg_temp.verify(pg_temp.denied(format('select * from public.fam_public_story(null,%L)', current_setting('test.status'))), 'proof cannot be replayed with another post ID');
select pg_temp.as_worker('fam_card_jpeg', '30000000-0000-0000-0000-000000000001');
select pg_temp.verify(public.fam_card_jpeg('30000000-0000-0000-0000-000000000001')='miss', 'Worker proof reads the card cache');
select pg_temp.as_worker('fam_photo_preview_id', '1000000000');
select pg_temp.verify(public.fam_photo_preview_id(1000000000) is null, 'Worker proof can query preview consent; public post has none');
reset role;

-- No ungated entry point is left for client roles, in either schema.
select pg_temp.verify(not exists(
  select 1 from unnest(array[
    'public.fam_public_post(uuid)', 'fam_private.fam_public_post(uuid)',
    'public.fam_public_sitemap()', 'fam_private.fam_public_sitemap()',
    'public.fam_public_status(text)', 'fam_private.fam_public_status(text)',
    'fam_private.fam_public_story(uuid,text)', 'fam_private.fam_public_status_sitemap()',
    'fam_private.read_card_jpeg(uuid)', 'fam_private.photo_preview_id(bigint)',
    'fam_private.assert_worker_proof(text,text)']) f, unnest(array['anon','authenticated']) r
  where has_function_privilege(r, f, 'execute')), 'ungated readers are closed to anon and authenticated');
select pg_temp.verify(not exists(
  select 1 from unnest(array[
    'public.fam_public_story(uuid,text)', 'public.fam_public_status_sitemap()',
    'public.fam_card_jpeg(uuid)', 'public.fam_photo_preview_id(bigint)',
    'public.fam_reserve_public_photo(uuid,bigint,text)']) f
  where has_function_privilege('authenticated', f, 'execute')), 'authenticated cannot call Worker-only RPCs');
-- Allowlist: a future RPC exposed to anon must be a conscious decision.
select pg_temp.verify((select array_agg(p.proname::text order by p.proname::text collate "C") from pg_proc p
  where p.pronamespace='public'::regnamespace and has_function_privilege('anon',p.oid,'execute')) =
  array['fam_card_jpeg','fam_claim_r2_cleanup','fam_ingest_quota','fam_photo_preview_id',
        'fam_public_status_sitemap','fam_public_story','fam_reserve_public_photo'],
  'anon-callable public RPCs match the reviewed HMAC-gated allowlist');
select pg_temp.verify(not public.fam_reserve_public_photo('30000000-0000-0000-0000-000000000001',
  extract(epoch from now())::bigint, repeat('0',64)), 'anonymous cannot reserve media without a Worker signature');
reset role;

create function pg_temp.photo_proof(post_id uuid, sent_at bigint) returns text language sql as $$
  select encode(extensions.hmac(convert_to(concat_ws(chr(10),'fam-r2-public-photo-v1',post_id,sent_at),'UTF8'),
    convert_to('synthetic-quota-key-32-characters','UTF8'),'sha256'),'hex')
$$;
with stamp as (select floor(extract(epoch from now()))::bigint n)
select pg_temp.verify(public.fam_reserve_public_photo('30000000-0000-0000-0000-000000000001',
  n, pg_temp.photo_proof('30000000-0000-0000-0000-000000000001', n)), 'valid Worker proof reserves a public R2 read') from stamp;
select pg_temp.verify((select reserved_total from fam_private.quota_metrics where metric='r2_class_b')=2,
  'public photos use the same Class B reservation counter');

update public.memberships set status='rejected'
where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and user_id='20000000-0000-0000-0000-000000000001';
select pg_temp.verify(not exists(select 1 from public.fam_public_sitemap()), 'revoking membership removes posts from sitemap');
select pg_temp.verify(not exists(select 1 from public.fam_public_post('30000000-0000-0000-0000-000000000001')),
  'revoked membership closes the public detail projection');
select pg_temp.verify(not exists(select 1 from public.fam_public_status(current_setting('test.status'))), 'revoked member cannot be found by numeric status');
set local role anon;
select pg_temp.verify(not exists(select 1 from pg_temp.story(null,current_setting('test.status'))), 'revoked membership closes public metrics');
select pg_temp.verify(pg_temp.status_sitemap()=0, 'revoking membership removes posts from the Worker sitemap');
reset role;
with stamp as (select floor(extract(epoch from now()))::bigint n)
select pg_temp.verify(not public.fam_reserve_public_photo('30000000-0000-0000-0000-000000000001',
  n, pg_temp.photo_proof('30000000-0000-0000-0000-000000000001', n)), 'revoked membership prevents signed photo reads') from stamp;

update public.memberships set status='approved'
where school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and user_id='20000000-0000-0000-0000-000000000001';
update public.posts set is_public=false where id='30000000-0000-0000-0000-000000000001';
select pg_temp.verify(not exists(select 1 from public.fam_public_post('30000000-0000-0000-0000-000000000001')),
  'owner privacy change hides the post');
set local role anon;
select pg_temp.verify(not exists(select 1 from pg_temp.story(null,current_setting('test.status'))), 'privacy change hides aggregate metrics too');
select pg_temp.verify(pg_temp.status_sitemap()=0, 'privacy change removes the post from the Worker sitemap');
reset role;
update public.posts set is_public=true where id='30000000-0000-0000-0000-000000000001';
delete from public.posts where id='30000000-0000-0000-0000-000000000001';
select pg_temp.verify(not exists(select 1 from public.fam_public_post('30000000-0000-0000-0000-000000000001'))
  and not exists(select 1 from public.fam_public_sitemap()), 'deletion removes both public lookups');
rollback;

