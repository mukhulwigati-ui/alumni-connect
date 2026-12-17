-- Restores the exact pre-20261217170000 entry points and grants.
-- Safe with either the old or the new (signing) Worker. Re-opens direct RPC access.
begin;

grant execute on function
  public.fam_public_post(uuid), fam_private.fam_public_post(uuid),
  public.fam_public_sitemap(), fam_private.fam_public_sitemap(),
  public.fam_public_status(text), fam_private.fam_public_status(text),
  public.fam_public_story(uuid, text), fam_private.fam_public_story(uuid, text),
  public.fam_public_status_sitemap(), fam_private.fam_public_status_sitemap(),
  public.fam_card_jpeg(uuid), fam_private.read_card_jpeg(uuid),
  public.fam_photo_preview_id(bigint), fam_private.photo_preview_id(bigint),
  public.fam_reserve_public_photo(uuid, bigint, text), fam_private.fam_reserve_public_photo(uuid, bigint, text)
  to anon, authenticated;

create or replace function public.fam_public_story(post_id uuid, requested_status text)
returns table(id uuid, body text, created_at timestamptz, photo_attached boolean,
              status_id text, mention_handle text, likes bigint, replies bigint,
              reposts bigint, views bigint)
language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.fam_public_story(post_id, requested_status);
end;

create or replace function public.fam_public_status_sitemap()
returns table (id uuid, status_id text, mention_handle text)
language sql stable security invoker set search_path = ''
begin atomic
  select * from fam_private.fam_public_status_sitemap();
end;

create or replace function public.fam_card_jpeg(target uuid) returns text
language sql stable security invoker set search_path = ''
begin atomic
  select fam_private.read_card_jpeg(target);
end;

create or replace function public.fam_photo_preview_id(requested_status bigint) returns uuid
language sql stable security invoker set search_path = ''
begin atomic
  select fam_private.photo_preview_id(requested_status);
end;

drop function fam_private.worker_public_story(uuid, text);
drop function fam_private.worker_public_status_sitemap();
drop function fam_private.worker_card_jpeg(uuid);
drop function fam_private.worker_photo_preview_id(bigint);
drop function fam_private.assert_worker_proof(text, text);

notify pgrst, 'reload schema';
commit;
