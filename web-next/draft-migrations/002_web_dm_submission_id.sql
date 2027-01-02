-- DRAFT ONLY: production migrations untouched. Add web-specific nonce while
-- keeping existing Flutter RPC and permissions unchanged.
begin;
alter table fam_private.direct_messages add column web_submission_id uuid;
create unique index dm_web_submission_unique on fam_private.direct_messages(school_id,sender_id,web_submission_id)
 where web_submission_id is not null;
create function fam_private.dm_send_web(sid uuid,peer uuid,message_text text,submission_id uuid)
returns bigint language plpgsql security definer set search_path='' as $$
declare found_id bigint; existing fam_private.direct_messages%rowtype;
begin
 if submission_id is null or not fam_private.dm_peer_visible(sid,peer,true)
    or not fam_private.terms_receipt(sid,'2026-12-26',false) then
  raise exception 'Pesan tidak tersedia' using errcode='42501';
 end if;
 if message_text is null or char_length(btrim(message_text)) not between 1 and 2000
    or message_text !~ '[^[:space:]]' or message_text ~* 'data:(image|video|audio)/' then
  raise exception 'Pesan harus berupa teks' using errcode='22023';
 end if;
 -- Same per-sender transaction lock as existing dm_send. The existing
 -- function retains its own peer/terms/rate checks and generates message IDs.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(sid::text || ':' || auth.uid()::text || ':dm',0));
 select * into existing from fam_private.direct_messages m
 where m.school_id=sid and m.sender_id=auth.uid() and m.web_submission_id=submission_id;
 if found then
  if existing.recipient_id=peer and existing.body=btrim(message_text) and existing.deleted_for_all_at is null and existing.sender_hidden_at is null then return existing.id; end if;
  raise exception 'Submission already used' using errcode='23505';
 end if;
 if fam_private.effective_quota('database') >= 3 then
  raise exception 'Community quota limited' using errcode='P0001';
 end if;
 found_id:=fam_private.dm_send(sid,peer,message_text);
 update fam_private.direct_messages set web_submission_id=submission_id where id=found_id and school_id=sid and sender_id=auth.uid();
 return found_id;
end;
$$;
create function public.fam_dm_send_web(sid uuid,peer uuid,message_text text,submission_id uuid)
returns bigint language sql security invoker set search_path='' as $$select fam_private.dm_send_web(sid,peer,message_text,submission_id);$$;
revoke all on function fam_private.dm_send_web(uuid,uuid,text,uuid),public.fam_dm_send_web(uuid,uuid,text,uuid) from public,anon,authenticated;
grant execute on function fam_private.dm_send_web(uuid,uuid,text,uuid),public.fam_dm_send_web(uuid,uuid,text,uuid) to authenticated;
commit;
