begin;

alter table public.posts add column is_public boolean not null default false;
alter table public.posts add constraint fam_public_post_content
  check (not is_public or (
    school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
    and not is_repost and original_post_id is null and body not like '[UMKM FAM]%'
  ));
grant insert (is_public), update (is_public) on public.posts to authenticated;
create index posts_public_share_time on public.posts (created_at desc, id desc) where is_public;

-- Owned by the migration role. Only the explicit RPC projections below may read it.
create view fam_private.shareable_posts as
select p.id, p.body, p.created_at, p.photo_attached
from public.posts p
join public.memberships m on m.school_id = p.school_id and m.user_id = p.author_id
where p.is_public and m.status = 'approved';
revoke all on fam_private.shareable_posts from public, anon, authenticated;

create function public.fam_public_post(post_id uuid)
returns table (id uuid, body text, created_at timestamptz, photo_attached boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.body, p.created_at, p.photo_attached
  from fam_private.shareable_posts p
  where p.id = post_id and (select fam_private.effective_quota('database')) < 3;
$$;
revoke all on function public.fam_public_post(uuid) from public, anon, authenticated;
grant execute on function public.fam_public_post(uuid) to anon, authenticated;

create function public.fam_public_sitemap()
returns table (id uuid)
language sql stable security definer set search_path = '' as $$
  select p.id from fam_private.shareable_posts p
  where (select fam_private.effective_quota('database')) < 3
  order by p.created_at desc, p.id desc limit 1000;
$$;
revoke all on function public.fam_public_sitemap() from public, anon, authenticated;
grant execute on function public.fam_public_sitemap() to anon, authenticated;

-- Public image requests reserve a Class B operation in the existing guard. The
-- Worker authenticates this RPC with the same private quota binding, using a
-- distinct signature namespace bound to one post and a short time window.
create function public.fam_reserve_public_photo(post_id uuid, sent_at bigint, signature text)
returns boolean language plpgsql security definer set search_path = '' as $$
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
$$;
revoke all on function public.fam_reserve_public_photo(uuid,bigint,text) from public, anon, authenticated;
grant execute on function public.fam_reserve_public_photo(uuid,bigint,text) to anon, authenticated;

commit;
