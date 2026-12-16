-- Bounded JPEG cache for approved link previews. Read access always checks the current post.
create table fam_private.card_jpegs (
 post_id uuid primary key references public.posts(id) on delete cascade,
 jpeg bytea not null check(octet_length(jpeg) between 4 and 49152),
 generated_at timestamptz not null default now()
);
alter table fam_private.card_jpegs enable row level security;
revoke all on fam_private.card_jpegs from public,anon,authenticated;

create function fam_private.read_card_jpeg(target uuid) returns text
language sql stable security definer set search_path='' as $$
 select case when c.post_id is null then 'miss' else encode(c.jpeg,'base64') end
 from public.posts p left join fam_private.card_jpegs c on c.post_id=p.id
 where p.id=target and p.photo_attached and
 (exists(select 1 from fam_private.shareable_posts v where v.id=p.id)
  or fam_private.photo_preview_id(p.status_id)=p.id)
 and fam_private.effective_quota('database') < 3 and fam_private.effective_quota('media_read') < 4
$$;
create function public.fam_card_jpeg(target uuid) returns text language sql stable set search_path=''
begin atomic select fam_private.read_card_jpeg(target); end;
revoke all on function fam_private.read_card_jpeg(uuid), public.fam_card_jpeg(uuid) from public;
grant execute on function fam_private.read_card_jpeg(uuid),public.fam_card_jpeg(uuid) to anon,authenticated,service_role;

create function fam_private.store_card_jpeg(target uuid, payload text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if length(payload)>65536 or payload not like '/9j/%' or fam_private.read_card_jpeg(target) is distinct from 'miss' then return; end if;
 perform pg_advisory_xact_lock(46771344);
 insert into fam_private.card_jpegs(post_id,jpeg) values(target,decode(payload,'base64')) on conflict do nothing;
 delete from fam_private.card_jpegs where post_id in
   (select post_id from fam_private.card_jpegs order by generated_at desc,post_id offset 24);
end $$;
create function public.fam_store_card_jpeg(target uuid,payload text) returns void language sql set search_path=''
begin atomic select fam_private.store_card_jpeg(target,payload); end;
revoke all on function fam_private.store_card_jpeg(uuid,text),public.fam_store_card_jpeg(uuid,text) from public,anon,authenticated;
grant execute on function fam_private.store_card_jpeg(uuid,text),public.fam_store_card_jpeg(uuid,text) to service_role;

create function fam_private.clear_card_jpeg() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='posts' then delete from fam_private.card_jpegs where post_id=old.id;
 else delete from fam_private.card_jpegs where post_id=old.post_id; end if;
 return null;
end $$;
revoke all on function fam_private.clear_card_jpeg() from public,anon,authenticated;
create trigger clear_card_after_revoke after delete on fam_private.photo_previews for each row execute function fam_private.clear_card_jpeg();
create trigger clear_card_after_change after update of photo_attached,is_public,author_id,school_id on public.posts
for each row execute function fam_private.clear_card_jpeg();
notify pgrst,'reload schema';