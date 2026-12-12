begin;
alter table public.posts add column photo_attached boolean not null default false;
grant update (photo_attached) on public.posts to authenticated;
alter table public.posts add constraint repost_has_no_photo check (not is_repost or not photo_attached);
notify pgrst, 'reload schema';
commit;
