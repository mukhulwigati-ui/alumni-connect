begin;
-- SQL-standard bodies bind the private function OIDs when this migration runs.
-- Clients need EXECUTE on the helpers but receive no new access to the private schema.
alter function public.fam_ingest_quota(text,text) set schema fam_private;
alter function public.fam_reserve_r2(integer,bigint,text) set schema fam_private;
alter function public.fam_claim_r2_cleanup(uuid,text) set schema fam_private;

create function public.fam_ingest_quota(payload text, signature text)
returns void language sql set search_path = ''
begin atomic
  select fam_private.fam_ingest_quota(payload, signature);
end;
create function public.fam_reserve_r2(bytes integer, sent_at bigint, signature text)
returns boolean language sql set search_path = ''
begin atomic
  select fam_private.fam_reserve_r2(bytes, sent_at, signature);
end;
create function public.fam_claim_r2_cleanup(batch_id uuid, proof text)
returns boolean language sql set search_path = ''
begin atomic
  select fam_private.fam_claim_r2_cleanup(batch_id, proof);
end;

revoke all on function public.fam_ingest_quota(text,text), public.fam_reserve_r2(integer,bigint,text),
  public.fam_claim_r2_cleanup(uuid,text) from public, anon, authenticated;
grant execute on function public.fam_ingest_quota(text,text), public.fam_claim_r2_cleanup(uuid,text) to anon;
grant execute on function public.fam_reserve_r2(integer,bigint,text) to authenticated;
notify pgrst, 'reload schema';
commit;
