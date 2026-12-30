begin;
-- The storage key is server-generated for each comment incarnation. A reused
-- client submission ID cannot resurrect an older comment's private object.
alter table public.post_comments
  add column photo_key uuid not null default gen_random_uuid(),
  add column photo_attached boolean not null default false;
create unique index post_comments_photo_key_idx on public.post_comments(photo_key);
grant update(photo_attached) on public.post_comments to authenticated;
create policy comments_attach_own_photo on public.post_comments for update to authenticated
  using (author_id=(select auth.uid())
    and body <> '[Komentar dihapus oleh pengelola]'
    and exists(select 1 from public.posts p where p.id=post_comments.post_id))
  with check (author_id=(select auth.uid()) and photo_attached
    and body <> '[Komentar dihapus oleh pengelola]'
    and exists(select 1 from public.posts p where p.id=post_comments.post_id));

-- Moderation must hide media as well as text. The Worker also checks the
-- tombstone on every read/write. Old clients can still read every text reply.
create function fam_private.hide_removed_comment_photo() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.body='[Komentar dihapus oleh pengelola]' then new.photo_attached=false; end if;
  return new;
end;
$$;
revoke all on function fam_private.hide_removed_comment_photo() from public,anon,authenticated;
create trigger fam_hide_removed_comment_photo before update of body on public.post_comments
for each row execute function fam_private.hide_removed_comment_photo();

-- Retain only opaque keys for safe, separate cleanup. Never delete post photos
-- or attach a deleted comment's object to a new comment with the same id.
create table fam_private.comment_photo_cleanup (
  photo_key uuid primary key,
  eligible_at timestamptz not null default now()+interval '1 hour',
  batch uuid, attempts integer not null default 0, deleted_at timestamptz
);
alter table fam_private.comment_photo_cleanup enable row level security;
revoke all on fam_private.comment_photo_cleanup from public,anon,authenticated;
create function fam_private.queue_removed_comment_photo() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  -- Queue every deleted row: an interrupted PUT may have written bytes before
  -- setting the marker. Moderation can also race with a PUT.
  if tg_op='DELETE' then
    insert into fam_private.comment_photo_cleanup(photo_key) values(old.photo_key) on conflict do nothing;
    return old;
  elsif new.body='[Komentar dihapus oleh pengelola]' and old.body<>new.body then
    insert into fam_private.comment_photo_cleanup(photo_key) values(old.photo_key) on conflict do nothing;
  end if;
  return new;
end;
$$;
revoke all on function fam_private.queue_removed_comment_photo() from public,anon,authenticated;
create trigger fam_queue_removed_comment_photo after delete or update of body on public.post_comments
for each row execute function fam_private.queue_removed_comment_photo();
create index comment_photo_cleanup_ready on fam_private.comment_photo_cleanup(eligible_at) where deleted_at is null;
create table fam_private.comment_photo_cleanup_batches (
  id uuid primary key default gen_random_uuid(),
  photo_keys uuid[] not null check(cardinality(photo_keys) between 1 and 100),
  sent_at timestamptz not null default now(), claimed_at timestamptz,
  request_id bigint, outcome text check(outcome in ('deleted','retry'))
);
alter table fam_private.comment_photo_cleanup_batches enable row level security;
revoke all on fam_private.comment_photo_cleanup_batches from public,anon,authenticated;

-- Independent namespace and proof; a comment cleanup must never delete a
-- post photo. No new secret, paid resource, or switch is introduced.
create function fam_private.claim_comment_photo_cleanup(batch_id uuid, proof text)
returns boolean language plpgsql security definer set search_path='' as $$
declare secret text;
begin
  if batch_id is null or proof is null or proof !~ '^[0-9a-f]{64}$' then return false; end if;
  select decrypted_secret into secret from vault.decrypted_secrets where name='fam_r2_cleanup_secret';
  if coalesce(length(secret),0)<32 or extensions.hmac(
    convert_to('fam-r2-comment-claim-v1'||chr(10)||batch_id::text,'UTF8'),
    convert_to(secret,'UTF8'),'sha256')<>decode(proof,'hex') then return false; end if;
  update fam_private.comment_photo_cleanup_batches b set claimed_at=now()
  where b.id=batch_id and b.claimed_at is null and b.outcome is null
    and b.sent_at>=now()-interval '5 minutes'
    and (select mode from fam_private.r2_cleanup_settings where singleton)='live'
    and not exists(select 1 from public.post_comments c
      where c.photo_key=any(b.photo_keys) and c.body<>'[Komentar dihapus oleh pengelola]');
  return found;
end;
$$;
create function public.fam_claim_comment_photo_cleanup(batch_id uuid, proof text)
returns boolean language sql security invoker set search_path='' as $$
  select fam_private.claim_comment_photo_cleanup(batch_id,proof);
$$;
revoke all on function fam_private.claim_comment_photo_cleanup(uuid,text),public.fam_claim_comment_photo_cleanup(uuid,text) from public,anon,authenticated;
grant execute on function fam_private.claim_comment_photo_cleanup(uuid,text),public.fam_claim_comment_photo_cleanup(uuid,text) to anon;

create function fam_private.dispatch_comment_photo_cleanup()
returns void language plpgsql set search_path='' as $$
declare endpoint text; secret text; keys uuid[]; batch_id uuid;
  payload text; signed_at text; proof text; http_id bigint;
begin
  if not pg_try_advisory_xact_lock(73482034) then return; end if;
  update fam_private.comment_photo_cleanup_batches b set outcome=case
    when b.claimed_at is not null and r.status_code=200 and
      case when pg_input_is_valid(r.content,'jsonb') then
        r.content::jsonb @> jsonb_build_object('batch',b.id,'action','delete','kind','comment','count',cardinality(b.photo_keys))
      else false end then 'deleted' else 'retry' end
  from net._http_response r where r.id=b.request_id and b.outcome is null and r.content_type like 'application/json%';
  update fam_private.comment_photo_cleanup_batches set outcome='retry' where outcome is null and sent_at<now()-interval '10 minutes';
  update fam_private.comment_photo_cleanup q set deleted_at=case when b.outcome='deleted' then now() else null end,
    eligible_at=now()+least(q.attempts,24)*interval '15 minutes',batch=null
  from fam_private.comment_photo_cleanup_batches b where q.batch=b.id and b.outcome is not null;
  delete from fam_private.comment_photo_cleanup_batches where sent_at<now()-interval '90 days' and outcome is not null;
  delete from fam_private.comment_photo_cleanup where deleted_at<now()-interval '90 days';
  if (select mode from fam_private.r2_cleanup_settings where singleton) is distinct from 'live' then return; end if;
  select decrypted_secret into endpoint from vault.decrypted_secrets where name='fam_r2_cleanup_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name='fam_r2_cleanup_secret';
  if coalesce(length(secret),0)<32 or coalesce(endpoint,'') !~ '^https://[a-z0-9.-]+[.]workers[.]dev/media/internal/cleanup$' then return; end if;
  select array_agg(q.photo_key order by q.photo_key) into keys from (
    select photo_key from fam_private.comment_photo_cleanup
    where deleted_at is null and batch is null and eligible_at<=now()
    order by eligible_at,photo_key limit 100
  ) q;
  if keys is null then return; end if;
  insert into fam_private.comment_photo_cleanup_batches(photo_keys) values(keys) returning id into batch_id;
  update fam_private.comment_photo_cleanup set batch=batch_id,attempts=attempts+1 where photo_key=any(keys);
  payload:=jsonb_build_object('batch',batch_id,'ids',keys,'action','delete','kind','comment')::text;
  signed_at:=floor(extract(epoch from clock_timestamp()))::bigint::text;
  proof:=encode(extensions.hmac(convert_to('fam-r2-cleanup-v2'||chr(10)||signed_at||chr(10)||payload,'UTF8'),
    convert_to(secret,'UTF8'),'sha256'),'hex');
  http_id:=net.http_post(url:=endpoint,headers:=jsonb_build_object('Content-Type','application/json',
    'X-FAM-Timestamp',signed_at,'X-FAM-Signature',proof),body:=jsonb_build_object('payload',payload),timeout_milliseconds:=20000);
  update fam_private.comment_photo_cleanup_batches set request_id=http_id where id=batch_id;
end;
$$;
revoke all on function fam_private.dispatch_comment_photo_cleanup() from public,anon,authenticated;
do $$ begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('fam-comment-photo-cleanup','7,22,37,52 * * * *','select fam_private.dispatch_comment_photo_cleanup()');
  end if;
end; $$;
notify pgrst,'reload schema';
commit;
