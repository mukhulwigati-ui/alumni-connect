-- Close direct Data API access to the public-sharing RPCs.
--
-- Before: anyone holding the publishable key could POST /rest/v1/rpc/<name> and
-- read public projections without passing the Worker rate limiter.
-- After:
--   * fam_public_post, fam_public_sitemap, fam_public_status: no client caller
--     exists, so anon and authenticated lose EXECUTE entirely.
--   * fam_public_story, fam_public_status_sitemap, fam_card_jpeg,
--     fam_photo_preview_id: called only by the Worker. They now require a
--     short-lived HMAC proof, bound to the function name and its arguments, in
--     the x-fam-worker-proof request header. The ungated private readers are no
--     longer executable by anon or authenticated.
--   * fam_reserve_public_photo: already HMAC-checked internally; only drop the
--     unneeded authenticated grant.
--
-- Deploy order: the signing Worker FIRST (the header is ignored by the old
-- functions), then this migration. Rollback: ops/rollback/20261217170000_*.sql
-- No new secret: reuses Vault fam_r2_quota_secret (= Worker MEDIA_QUOTA_SECRET)
-- under its own signature namespace.
begin;

do $$
begin
  if coalesce((select length(decrypted_secret) from vault.decrypted_secrets
               where name = 'fam_r2_quota_secret'), 0) < 32
     and exists (select 1 from public.posts where is_public) then
    raise exception 'Refusing to gate public reads: Vault fam_r2_quota_secret is missing or too short';
  end if;
end $$;

create function fam_private.assert_worker_proof(fn text, args text)
returns void language plpgsql stable set search_path = '' as $$
declare
  secret text;
  proof text;
  stamp bigint;
begin
  proof := nullif(current_setting('request.headers', true), '')::jsonb ->> 'x-fam-worker-proof';
  if proof is null or proof !~ '^[0-9]{10}\.[0-9a-f]{64}$' then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  stamp := split_part(proof, '.', 1)::bigint;
  if stamp < extract(epoch from now()) - 60 or stamp > extract(epoch from now()) + 15 then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'fam_r2_quota_secret';
  if coalesce(length(secret), 0) < 32 or extensions.hmac(
      convert_to(concat_ws(chr(10), 'fam-public-rpc-v1', fn, args, stamp), 'UTF8'),
      convert_to(secret, 'UTF8'), 'sha256') is distinct from decode(split_part(proof, '.', 2), 'hex') then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
end $$;
-- Only called from the owner-privileged entry points below.
revoke all on function fam_private.assert_worker_proof(text, text) from public, anon, authenticated, service_role;

create function fam_private.worker_public_story(post_id uuid, requested_status text)
returns table(id uuid, body text, created_at timestamptz, photo_attached boolean,
              status_id text, mention_handle text, likes bigint, replies bigint,
              reposts bigint, views bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform fam_private.assert_worker_proof('fam_public_story',
    coalesce(post_id::text, '') || '|' || coalesce(requested_status, ''));
  return query select * from fam_private.fam_public_story(post_id, requested_status);
end $$;

create function fam_private.worker_public_status_sitemap()
returns table (id uuid, status_id text, mention_handle text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform fam_private.assert_worker_proof('fam_public_status_sitemap', '');
  return query select * from fam_private.fam_public_status_sitemap();
end $$;

create function fam_private.worker_card_jpeg(target uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  perform fam_private.assert_worker_proof('fam_card_jpeg', coalesce(target::text, ''));
  return fam_private.read_card_jpeg(target);
end $$;

create function fam_private.worker_photo_preview_id(requested_status bigint)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  perform fam_private.assert_worker_proof('fam_photo_preview_id', coalesce(requested_status::text, ''));
  return fam_private.photo_preview_id(requested_status);
end $$;

revoke all on function
  fam_private.worker_public_story(uuid, text),
  fam_private.worker_public_status_sitemap(),
  fam_private.worker_card_jpeg(uuid),
  fam_private.worker_photo_preview_id(bigint)
  from public, anon, authenticated, service_role;
grant execute on function
  fam_private.worker_public_story(uuid, text),
  fam_private.worker_public_status_sitemap(),
  fam_private.worker_card_jpeg(uuid),
  fam_private.worker_photo_preview_id(bigint)
  to anon;

create or replace function public.fam_public_story(post_id uuid, requested_status text)
returns table(id uuid, body text, created_at timestamptz, photo_attached boolean,
              status_id text, mention_handle text, likes bigint, replies bigint,
              reposts bigint, views bigint)
language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.worker_public_story(post_id, requested_status);
end;

create or replace function public.fam_public_status_sitemap()
returns table (id uuid, status_id text, mention_handle text)
language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.worker_public_status_sitemap();
end;

create or replace function public.fam_card_jpeg(target uuid) returns text
language sql stable security invoker set search_path = ''
begin atomic
  select fam_private.worker_card_jpeg(target);
end;

create or replace function public.fam_photo_preview_id(requested_status bigint) returns uuid
language sql stable security invoker set search_path = ''
begin atomic
  select fam_private.worker_photo_preview_id(requested_status);
end;

revoke execute on function
  public.fam_public_post(uuid), fam_private.fam_public_post(uuid),
  public.fam_public_sitemap(), fam_private.fam_public_sitemap(),
  public.fam_public_status(text), fam_private.fam_public_status(text),
  fam_private.fam_public_story(uuid, text),
  fam_private.fam_public_status_sitemap(),
  fam_private.read_card_jpeg(uuid),
  fam_private.photo_preview_id(bigint),
  public.fam_public_story(uuid, text),
  public.fam_public_status_sitemap(),
  public.fam_card_jpeg(uuid),
  public.fam_photo_preview_id(bigint),
  public.fam_reserve_public_photo(uuid, bigint, text),
  fam_private.fam_reserve_public_photo(uuid, bigint, text)
  from public, authenticated;

revoke execute on function
  public.fam_public_post(uuid), fam_private.fam_public_post(uuid),
  public.fam_public_sitemap(), fam_private.fam_public_sitemap(),
  public.fam_public_status(text), fam_private.fam_public_status(text),
  fam_private.fam_public_story(uuid, text),
  fam_private.fam_public_status_sitemap(),
  fam_private.read_card_jpeg(uuid),
  fam_private.photo_preview_id(bigint)
  from anon;

notify pgrst, 'reload schema';
commit;
