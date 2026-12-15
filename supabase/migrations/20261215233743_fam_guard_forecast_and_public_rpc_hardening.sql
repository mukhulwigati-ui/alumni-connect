-- Synchronize numeric routes already present in production; existing IDs remain unchanged.
alter table public.posts add column if not exists status_id bigint generated always as identity (start with 1000000000);
create unique index if not exists posts_status_id_unique on public.posts(status_id);
grant select(status_id) on public.posts to authenticated;

-- Public RPC names and authorized projections remain identical; only private
-- functions run with owner privileges. SQL-standard bodies bind helper OIDs.

CREATE OR REPLACE FUNCTION fam_private.fam_public_post(post_id uuid)
 RETURNS TABLE(id uuid, body text, created_at timestamp with time zone, photo_attached boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.id, p.body, p.created_at, p.photo_attached
  from fam_private.shareable_posts p
  where p.id = post_id and (select fam_private.effective_quota('database')) < 3;
$function$
;
revoke all on function fam_private.fam_public_post(uuid) from public, anon, authenticated, service_role;
grant execute on function fam_private.fam_public_post(uuid) to anon, authenticated;
create or replace function public.fam_public_post(post_id uuid)
returns table (id uuid, body text, created_at timestamptz, photo_attached boolean) language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.fam_public_post(post_id);
end;
revoke all on function public.fam_public_post(uuid) from public, anon, authenticated;
grant execute on function public.fam_public_post(uuid) to anon, authenticated;

CREATE OR REPLACE FUNCTION fam_private.fam_public_sitemap()
 RETURNS TABLE(id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.id from fam_private.shareable_posts p
  where (select fam_private.effective_quota('database')) < 3
  order by p.created_at desc, p.id desc limit 1000;
$function$
;
revoke all on function fam_private.fam_public_sitemap() from public, anon, authenticated, service_role;
grant execute on function fam_private.fam_public_sitemap() to anon, authenticated;
create or replace function public.fam_public_sitemap()
returns table (id uuid) language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.fam_public_sitemap();
end;
revoke all on function public.fam_public_sitemap() from public, anon, authenticated;
grant execute on function public.fam_public_sitemap() to anon, authenticated;

CREATE OR REPLACE FUNCTION fam_private.fam_public_status(requested_status text)
 RETURNS TABLE(id uuid, body text, created_at timestamp with time zone, photo_attached boolean, status_id text, mention_handle text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
select s.id,s.body,s.created_at,s.photo_attached,p.status_id::text,m.mention_handle
from fam_private.shareable_posts s
join public.posts p on p.id=s.id
join public.memberships m on m.school_id=p.school_id and m.user_id=p.author_id and m.status='approved'
where p.status_id = case when requested_status ~ '^[1-9][0-9]{0,18}$' then case when requested_status::numeric <= 9223372036854775807 then requested_status::bigint end end
and m.mention_handle ~ '^[a-z0-9_]{3,30}$'
and (select fam_private.effective_quota('database')) < 3;
$function$
;
revoke all on function fam_private.fam_public_status(text) from public, anon, authenticated, service_role;
grant execute on function fam_private.fam_public_status(text) to anon, authenticated;
create or replace function public.fam_public_status(requested_status text)
returns table (id uuid, body text, created_at timestamptz, photo_attached boolean, status_id text, mention_handle text) language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.fam_public_status(requested_status);
end;
revoke all on function public.fam_public_status(text) from public, anon, authenticated;
grant execute on function public.fam_public_status(text) to anon, authenticated;

CREATE OR REPLACE FUNCTION fam_private.fam_public_status_sitemap()
 RETURNS TABLE(id uuid, status_id text, mention_handle text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
select s.id,p.status_id::text,m.mention_handle
from fam_private.shareable_posts s
join public.posts p on p.id=s.id
join public.memberships m on m.school_id=p.school_id and m.user_id=p.author_id and m.status='approved'
where m.mention_handle ~ '^[a-z0-9_]{3,30}$'
and (select fam_private.effective_quota('database')) < 3
order by s.created_at desc,s.id desc limit 1000;
$function$
;
revoke all on function fam_private.fam_public_status_sitemap() from public, anon, authenticated, service_role;
grant execute on function fam_private.fam_public_status_sitemap() to anon, authenticated;
create or replace function public.fam_public_status_sitemap()
returns table (id uuid, status_id text, mention_handle text) language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.fam_public_status_sitemap();
end;
revoke all on function public.fam_public_status_sitemap() from public, anon, authenticated;
grant execute on function public.fam_public_status_sitemap() to anon, authenticated;

CREATE OR REPLACE FUNCTION fam_private.fam_reserve_public_photo(post_id uuid, sent_at bigint, signature text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  secret text;
  metric fam_private.quota_metrics%rowtype;
  next_count bigint;
begin
  if post_id is null or sent_at is null
     or sent_at < extract(epoch from now()) - 60 or sent_at > extract(epoch from now()) + 15
     or signature is null or signature !~ '^[0-9a-f]{64}$' then return false; end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'fam_r2_quota_secret';
  if coalesce(length(secret), 0) < 32 or extensions.hmac(convert_to(
      concat_ws(chr(10), 'fam-r2-public-photo-v1', post_id, sent_at), 'UTF8'),
      convert_to(secret, 'UTF8'), 'sha256') <> decode(signature, 'hex') then return false; end if;
  if fam_private.effective_quota('database') >= 3 or fam_private.effective_quota('media_read') >= 4
     or not exists (select 1 from fam_private.shareable_posts p where p.id = post_id and p.photo_attached)
     then return false; end if;
  select * into metric from fam_private.quota_metrics q where q.metric = 'r2_class_b' for update;
  if not found or fam_private.quota_stale(metric) then return false; end if;
  next_count := greatest(metric.used, metric.reserved_total) + 1;
  if next_count >= metric.ceiling * .95 then return false; end if;
  update fam_private.quota_metrics q
  set reserved_total = next_count, last_reservation_at = now(),
      mode = fam_private.quota_level(next_count, metric.ceiling, metric.mode)
  where q.metric = 'r2_class_b';
  return true;
end;
$function$
;
revoke all on function fam_private.fam_reserve_public_photo(uuid,bigint,text) from public, anon, authenticated, service_role;
grant execute on function fam_private.fam_reserve_public_photo(uuid,bigint,text) to anon, authenticated;
create or replace function public.fam_reserve_public_photo(post_id uuid, sent_at bigint, signature text)
returns boolean language sql security invoker set search_path = ''
begin atomic
  select fam_private.fam_reserve_public_photo(post_id,sent_at,signature);
end;
revoke all on function public.fam_reserve_public_photo(uuid,bigint,text) from public, anon, authenticated;
grant execute on function public.fam_reserve_public_photo(uuid,bigint,text) to anon, authenticated;

-- Read only aggregate cleanup status. Never expose IDs, keys, secrets, or alter mode.
create or replace function fam_private.read_cleanup_health(sid uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if auth.uid() is null or not fam_private.fam_is_admin(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  select jsonb_build_object(
    'mode',s.mode,'verified_preview_at',s.verified_preview_at,
    'auto_enable_after_preview',s.auto_enable_after_preview,
    'candidates',(select count(*) from fam_private.r2_retention_candidates),
    'queued',(select count(*) from fam_private.r2_cleanup_queue where deleted_at is null),
    'last_outcome',(select outcome from fam_private.r2_cleanup_batches order by sent_at desc limit 1),
    'last_batch_at',(select max(sent_at) from fam_private.r2_cleanup_batches)
  ) into result from fam_private.r2_cleanup_settings s where s.singleton;
  return result;
end;
$$;
revoke all on function fam_private.read_cleanup_health(uuid) from public, anon, authenticated, service_role;
grant execute on function fam_private.read_cleanup_health(uuid) to authenticated;

create or replace function public.fam_quota_dashboard(sid uuid)
returns jsonb language sql stable set search_path = '' as $$
  select fam_private.read_quota_dashboard(sid) ||
    jsonb_build_object('app_egress', fam_private.read_app_egress(sid),
                       'cleanup_health', fam_private.read_cleanup_health(sid));
$$;
revoke all on function public.fam_quota_dashboard(uuid) from public, anon, authenticated;
grant execute on function public.fam_quota_dashboard(uuid) to authenticated;
notify pgrst, 'reload schema';
