-- Candidate-only. Invoker functions reuse existing recipient/visibility RLS.
-- Do not apply to production until hosted query plans and parity are reviewed.
create or replace function public.fam_web_notifications(sid uuid, page_offset integer default 0, badge_only boolean default false)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
  result jsonb;
  unread integer;
  inbox_unread bigint;
begin
  if sid is distinct from '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid or not public.is_approved_member(sid)
     or page_offset is null or page_offset<0 or page_offset>270 or page_offset%30<>0 then
    raise exception 'Not available' using errcode='42501';
  end if;
  select least(100,count(*)) into unread from (
    (select 1 from public.reply_notifications n join public.post_comments c on c.id=n.comment_id
     join public.posts p on p.id=c.post_id where n.recipient_id=auth.uid() and p.school_id=sid and n.read_at is null limit 100)
    union all
    (select 1 from public.alumni_mentions n join public.posts p on p.id=n.post_id
     where n.recipient_id=auth.uid() and p.school_id=sid and n.read_at is null limit 100)
    union all
    (select 1 from public.fam_registration_notifications n where n.school_id=sid and n.read_at is null limit 100)
  ) bounded;
  select least(100,coalesce(public.fam_dm_unread(sid),0)) into inbox_unread;
  if badge_only then return jsonb_build_object('unread',unread,'inbox',inbox_unread,'rows','[]'::jsonb,'more',false);end if;
  with notices as (
    (select 'reply'::text kind,n.comment_id id,c.post_id,c.id comment_id,c.author_id actor_id,left(c.body,240) snippet,
      null::text registration_status,c.created_at,n.read_at
      from public.reply_notifications n join public.post_comments c on c.id=n.comment_id join public.posts p on p.id=c.post_id
      where n.recipient_id=auth.uid() and p.school_id=sid
      order by (n.read_at is not null),c.created_at desc,n.comment_id desc limit 100)
    union all
    (select 'mention',n.id,n.post_id,n.comment_id,n.actor_id,null::text,null::text,n.created_at,n.read_at
      from public.alumni_mentions n join public.posts p on p.id=n.post_id where n.recipient_id=auth.uid() and p.school_id=sid
      order by (n.read_at is not null),n.created_at desc,n.id desc limit 100)
    union all
    (select 'registration',n.id,null::uuid,null::uuid,null::uuid,null::text,n.registration_status,n.created_at,n.read_at
      from public.fam_registration_notifications n where n.school_id=sid
      order by (n.read_at is not null),n.created_at desc,n.id desc limit 100)
  ), paged as (
    select n.*,m.display_name actor from notices n left join public.memberships m on m.school_id=sid and m.user_id=n.actor_id
      order by (n.read_at is not null),n.created_at desc,n.kind,n.id desc limit 31 offset page_offset
  ), first_page as (
    select kind,id,post_id,comment_id,actor,snippet,registration_status,created_at,read_at from paged
    order by (read_at is not null),created_at desc,kind,id desc limit 30
  )
  select jsonb_build_object('unread',unread,'inbox',inbox_unread,'rows',coalesce((select jsonb_agg(to_jsonb(first_page) order by (read_at is not null),created_at desc,kind,id desc) from first_page),'[]'::jsonb),'more',(select count(*)>30 from paged)) into result;
  return result;
end;$$;
revoke all on function public.fam_web_notifications(uuid,integer,boolean) from public,anon;
grant execute on function public.fam_web_notifications(uuid,integer,boolean) to authenticated;

create or replace function public.fam_web_open_notification(sid uuid, notice_kind text, notice_id uuid)
returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare
  pid uuid;
  cid uuid;
  nid uuid;
begin
  if sid is distinct from '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid or not public.is_approved_member(sid)
     or public.fam_quota_mode()>=3 then raise exception 'Not available' using errcode='42501'; end if;
  if notice_kind='reply' then
    select c.post_id,c.id,n.comment_id into pid,cid,nid
      from public.reply_notifications n join public.post_comments c on c.id=n.comment_id join public.posts p on p.id=c.post_id
      where n.recipient_id=auth.uid() and n.comment_id=notice_id and p.school_id=sid;
    if nid is not null then update public.reply_notifications set read_at=now() where recipient_id=auth.uid() and comment_id=nid and read_at is null;end if;
  elsif notice_kind='mention' then
    select n.post_id,n.comment_id,n.id into pid,cid,nid from public.alumni_mentions n join public.posts p on p.id=n.post_id
      where n.recipient_id=auth.uid() and n.id=notice_id and p.school_id=sid;
    if nid is not null then update public.alumni_mentions set read_at=now() where recipient_id=auth.uid() and id=nid and read_at is null;end if;
  elsif notice_kind='registration' then
    select n.id into nid from public.fam_registration_notifications n where n.id=notice_id and n.school_id=sid;
    if nid is not null then update public.fam_registration_notifications set read_at=now() where id=nid and school_id=sid and read_at is null;end if;
  end if;
  if nid is null then return null;end if;
  return jsonb_build_object('kind',notice_kind,'post_id',pid,'comment_id',cid);
end;$$;
revoke all on function public.fam_web_open_notification(uuid,text,uuid) from public,anon;
grant execute on function public.fam_web_open_notification(uuid,text,uuid) to authenticated;
