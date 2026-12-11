create table if not exists public.reply_notifications (
 recipient_id uuid not null references auth.users(id) on delete cascade,
 comment_id uuid not null references public.post_comments(id) on delete cascade,
 read_at timestamptz,
 primary key(recipient_id,comment_id)
);
alter table public.reply_notifications enable row level security;
revoke all on public.reply_notifications from anon, authenticated;
grant select on public.reply_notifications to authenticated;
grant update(read_at) on public.reply_notifications to authenticated;
drop policy if exists own_reply_notifications on public.reply_notifications;
create policy own_reply_notifications on public.reply_notifications for select to authenticated using (recipient_id=auth.uid());
drop policy if exists read_reply_notifications on public.reply_notifications;
create policy read_reply_notifications on public.reply_notifications for update to authenticated using (recipient_id=auth.uid()) with check (recipient_id=auth.uid());
create or replace function public.notify_fam_reply() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.reply_notifications(recipient_id,comment_id)
 select distinct recipient, new.id from (
 select author_id as recipient from public.posts where id=new.post_id
 union select author_id from public.post_comments where id=new.parent_id
 ) r where recipient<>new.author_id
 on conflict do nothing;
 return new;
end; $$;
revoke all on function public.notify_fam_reply() from public, anon, authenticated;
drop trigger if exists fam_reply_notification on public.post_comments;
create trigger fam_reply_notification after insert on public.post_comments for each row execute function public.notify_fam_reply();
