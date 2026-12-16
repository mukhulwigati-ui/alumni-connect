create table fam_private.photo_previews (
 post_id uuid primary key references public.posts(id) on delete cascade,
 owner_id uuid not null
);
alter table fam_private.photo_previews enable row level security;
revoke all on fam_private.photo_previews from public,anon,authenticated;

create function fam_private.set_photo_preview(target uuid, enabled boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid := auth.uid();
begin
 if actor is null or enabled is null then return false; end if;
 if not enabled then
   delete from fam_private.photo_previews where post_id=target and owner_id=actor;
   return true;
 end if;
 perform 1 from public.posts p join public.memberships m on m.school_id=p.school_id and m.user_id=p.author_id
 where p.id=target and p.author_id=actor and m.status='approved' and p.photo_attached
 and not p.is_public and not p.is_repost and p.original_post_id is null for update of p;
 if not found then return false; end if;
 insert into fam_private.photo_previews values(target,actor) on conflict do nothing;
 return true;
end $$;
create function public.fam_set_photo_preview(target uuid, enabled boolean) returns boolean
language sql set search_path='' begin atomic select fam_private.set_photo_preview(target,enabled); end;
revoke all on function fam_private.set_photo_preview(uuid,boolean), public.fam_set_photo_preview(uuid,boolean) from public,anon;
grant execute on function fam_private.set_photo_preview(uuid,boolean),public.fam_set_photo_preview(uuid,boolean) to authenticated;

create function fam_private.photo_preview_id(requested_status bigint) returns uuid
language sql stable security definer set search_path='' as $$
 select p.id from public.posts p join fam_private.photo_previews c on c.post_id=p.id and c.owner_id=p.author_id
 join public.memberships m on m.school_id=p.school_id and m.user_id=p.author_id
 where p.status_id=requested_status and m.status='approved' and p.photo_attached and not p.is_public
 and not p.is_repost and p.original_post_id is null limit 1
$$;
create function public.fam_photo_preview_id(requested_status bigint) returns uuid
language sql stable set search_path='' begin atomic select fam_private.photo_preview_id(requested_status); end;
revoke all on function fam_private.photo_preview_id(bigint), public.fam_photo_preview_id(bigint) from public;
grant execute on function fam_private.photo_preview_id(bigint), public.fam_photo_preview_id(bigint) to anon,authenticated;

create function fam_private.reset_photo_preview() returns trigger language plpgsql security definer set search_path='' as $$
begin
 delete from fam_private.photo_previews where post_id=old.id;
 return new;
end $$;
revoke all on function fam_private.reset_photo_preview() from public,anon,authenticated;
create trigger reset_photo_preview after update of is_public,photo_attached,author_id,school_id on public.posts
for each row when (old.is_public is distinct from new.is_public or old.photo_attached is distinct from new.photo_attached or old.author_id is distinct from new.author_id or old.school_id is distinct from new.school_id)
execute function fam_private.reset_photo_preview();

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
     or (not exists (select 1 from fam_private.shareable_posts p where p.id = post_id and p.photo_attached)
         and not exists (select 1 from public.posts p where p.id = post_id and fam_private.photo_preview_id(p.status_id) = p.id))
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
notify pgrst,'reload schema';
