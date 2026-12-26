-- Production-only: the staging/import ledger and control row already exist.
-- Do not enable dispatch or schedule jobs in a migration.
begin;
do $check$
begin
  if not exists (select 1 from fam_private.alumni_invite_control
                 where singleton=true and mode='disabled' for update) then
    raise exception 'Disable alumni invitation dispatch before migration';
  end if;
  if exists (select 1 from public.fam_alumni_import_20261222
             where invite_last_error in ('queued','sending')) then
    raise exception 'Resolve in-flight invites before migration';
  end if;
end
$check$;


-- Install the extension transactionally; do not alter any existing extension.
do $check$
begin
  if exists(select 1 from pg_extension where extname='http') then
    raise exception 'HTTP extension already installed; review separately';
  end if;
  if exists(select 1 from cron.job where command ilike '%dispatch_alumni_invites%') then
    raise exception 'Unschedule prior alumni dispatch before migration';
  end if;
end
$check$;
create extension http with schema extensions version '1.6';

-- Restrict only extension-member functions. Any ineffective revoke fails the
-- transaction; extension installation is rolled back and no sender enabled.
do $acl$
declare f record;
begin
  for f in select p.oid::regprocedure as signature
    from pg_proc p join pg_depend d on d.classid='pg_proc'::regclass and d.objid=p.oid
    join pg_extension e on d.refclassid='pg_extension'::regclass and d.refobjid=e.oid
    where e.extname='http' and d.deptype='e'
  loop
    execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
  end loop;
end
$acl$;

create or replace function fam_private.alumni_invite_http_acl_safe()
returns boolean language sql stable security invoker set search_path to ''
as $guard$
  select exists(select 1 from pg_catalog.pg_extension e
    join pg_catalog.pg_namespace n on n.oid=e.extnamespace
    where e.extname='http' and e.extversion='1.6' and n.nspname='extensions')
  and exists(select 1 from pg_catalog.pg_proc p
    join pg_catalog.pg_depend d on d.classid='pg_proc'::regclass and d.objid=p.oid
    join pg_catalog.pg_extension e on d.refclassid='pg_extension'::regclass and d.refobjid=e.oid
    where e.extname='http' and d.deptype='e')
  and not exists(select 1 from pg_catalog.pg_proc p
    join pg_catalog.pg_depend d on d.classid='pg_proc'::regclass and d.objid=p.oid
    join pg_catalog.pg_extension e on d.refclassid='pg_extension'::regclass and d.refobjid=e.oid
    where e.extname='http' and d.deptype='e'
      and (pg_catalog.has_function_privilege('anon',p.oid,'EXECUTE')
        or pg_catalog.has_function_privilege('authenticated',p.oid,'EXECUTE')
        or pg_catalog.has_function_privilege('service_role',p.oid,'EXECUTE')))
  and pg_catalog.has_schema_privilege('postgres','extensions','USAGE')
  and pg_catalog.has_function_privilege('postgres','extensions.http(extensions.http_request)','EXECUTE')
  and pg_catalog.has_function_privilege('postgres','extensions.http_reset_curlopt()','EXECUTE');
$guard$;
revoke all on function fam_private.alumni_invite_http_acl_safe() from public,anon,authenticated,service_role;
do $check$
begin
  if not fam_private.alumni_invite_http_acl_safe() then
    raise exception 'HTTP extension privileges not safely restricted';
  end if;
end
$check$;
create or replace function fam_private.dispatch_alumni_invites()
returns integer
language plpgsql
security invoker
set search_path to ''
as $function$
declare
  control fam_private.alumni_invite_control%rowtype;
  recent_hour integer;
  recent_day integer;
  calendar_day integer;
  batch_limit integer;
  batch_id uuid := pg_catalog.gen_random_uuid();
  picked integer[];
begin
  if not pg_catalog.pg_try_advisory_xact_lock(19691222,20261227) then return 0; end if;
  select * into control from fam_private.alumni_invite_control where singleton=true for update;
  if not found or control.mode='disabled' then return 0; end if;

  if not fam_private.alumni_invite_http_acl_safe() or control.enabled_at is null or exists (
    select 1 from public.fam_alumni_import_20261222 i
      where (i.invite_last_error in ('queued','sending')
        and (i.invite_attempted_at is null or i.invite_attempted_at <= now()-interval '5 minutes'))
      or (i.invite_attempted_at >= control.enabled_at and
        ((i.invite_last_error is not null and i.invite_last_error not in ('queued','sending'))
         or (i.invite_sent_at is null and i.invite_last_error is null)))
  ) then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return 0;
  end if;
  -- Never overlap batches, even if a cron tick is concurrent.
  if exists (select 1 from public.fam_alumni_import_20261222
      where invite_last_error in ('queued','sending')) then return 0; end if;

  select count(*)::integer into recent_hour from public.fam_alumni_import_20261222
    where invite_attempted_at > now()-interval '1 hour';
  select count(*)::integer into recent_day from public.fam_alumni_import_20261222
    where invite_attempted_at > now()-interval '24 hours';
  select count(*)::integer into calendar_day from public.fam_alumni_import_20261222
    where invite_attempted_at >= (date_trunc('day',now() at time zone 'Asia/Jakarta') at time zone 'Asia/Jakarta');
  -- Count attempts, not only confirmed sends, and reserve ordinary auth capacity.
  batch_limit := least(4,24-recent_hour,280-recent_day,280-calendar_day);
  if control.mode='pilot' then batch_limit := least(batch_limit,1); end if;
  if batch_limit <= 0 then return 0; end if;

  select array_agg(s.source_row) into picked from (
    select i.source_row from public.fam_alumni_import_20261222 i
      where i.state='ready'
        and i.email is not null and trim(i.email)<>''
        and i.invite_sent_at is null and i.invite_attempt_count=0
        and i.invite_last_error is null and i.auth_user_id is null
        and i.invite_attempted_at is null and i.invite_batch_id is null
        and (control.mode='bulk' or i.source_row=control.pilot_source_row)
        and not exists(select 1 from auth.users u where lower(trim(u.email))=lower(trim(i.email)))
        and not exists(select 1 from public.fam_alumni_import_20261222 d
                       where d.source_row<>i.source_row and d.state='ready'
                       and lower(trim(d.email))=lower(trim(i.email)))
      order by i.source_row
      limit batch_limit for update of i skip locked
  ) s;
  if picked is null then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return 0;
  end if;

  update public.fam_alumni_import_20261222
    set invite_attempted_at=now(),
        invite_batch_id=batch_id,
        invite_attempt_count=invite_attempt_count+1,
        invite_last_error='queued'
    where source_row=any(picked);
  -- Commit this transaction before the separate synchronous send.
  return cardinality(picked);
end
$function$;


-- A separate cron transaction, after phase one has committed. No row locks on
-- ledger or Auth users during HTTPS, so the existing Edge worker can claim.
create or replace function fam_private.send_queued_alumni_invites()
returns integer language plpgsql security invoker set search_path to ''
as $function$
declare
  control fam_private.alumni_invite_control%rowtype;
  picked_batch uuid;
  picked_count integer;
  distinct_batches integer;
  valid_queue boolean;
  job_token text;
  gateway_jwt text;
  reply_status integer;
  reply_body text;
  counts jsonb;
  sent_count integer;
  failed_count integer;
  held_count integer;
begin
  if not pg_catalog.pg_try_advisory_xact_lock(19691222,20261227) then return 0; end if;
  select * into control from fam_private.alumni_invite_control where singleton=true;
  if not found or control.mode='disabled' then return 0; end if;
  if not fam_private.alumni_invite_http_acl_safe() or control.enabled_at is null then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return 0;
  end if;
  -- An interrupted previous sender is never retried while Edge is still
  -- processing. Stale state is stopped by the next phase-one tick.
  if exists(select 1 from public.fam_alumni_import_20261222 where invite_last_error='sending') then
    return 0;
  end if;
  select count(*)::integer,count(distinct i.invite_batch_id)::integer,
      min(i.invite_batch_id::text)::uuid,
      bool_and(i.invite_batch_id is not null and i.invite_attempted_at is not null
        and i.invite_attempted_at >= control.enabled_at
        and i.invite_attempted_at > now()-interval '5 minutes'
        and i.state='ready' and i.invite_attempt_count=1
        and i.invite_sent_at is null and i.auth_user_id is null
        and i.email is not null and trim(i.email)<>''
        and (control.mode='bulk' or i.source_row=control.pilot_source_row)
        and not exists(select 1 from auth.users u where lower(trim(u.email))=lower(trim(i.email))))
    into picked_count,distinct_batches,picked_batch,valid_queue
    from public.fam_alumni_import_20261222 i where i.invite_last_error='queued';
  if picked_count=0 then return 0; end if;
  if picked_count>4 or (control.mode='pilot' and picked_count<>1)
     or distinct_batches<>1 or not coalesce(valid_queue,false)
     or exists(select 1 from public.fam_alumni_import_20261222 i
        where i.invite_attempted_at>=control.enabled_at
        and i.invite_last_error is not null and i.invite_last_error not in ('queued','sending')) then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return 0;
  end if;
  -- Vault values are used only in a private in-memory call. Never include
  -- headers, response content, parameters, or exception details in logs.
  select decrypted_secret into job_token from vault.decrypted_secrets where name='fam_alumni_invite_job_token';
  select decrypted_secret into gateway_jwt from vault.decrypted_secrets where name='fam_alumni_invite_gateway_jwt';
  if job_token is null or gateway_jwt is null then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return 0;
  end if;
  if not exists(select 1 from fam_private.alumni_invite_control
      where singleton=true and mode=control.mode and enabled_at=control.enabled_at) then return 0; end if;
  begin
    perform extensions.http_reset_curlopt();
    perform pg_catalog.set_config('http.curlopt_connecttimeout_ms','3000',true);
    perform pg_catalog.set_config('http.curlopt_timeout_ms','45000',true);
    select response.status,response.content into reply_status,reply_body
      from extensions.http(row(
        'POST'::extensions.http_method,
        'https://wkcqdolvkggokbpiyelc.supabase.co/functions/v1/fam-alumni-invite-dispatch',
        array[
          row('Authorization','Bearer '||gateway_jwt)::extensions.http_header,
          row('X-Fam-Invite-Token',job_token)::extensions.http_header
        ],
        'application/json',jsonb_build_object('batch_id',picked_batch)::text
      )::extensions.http_request) response;
    if reply_status is distinct from 200 then raise exception 'invite request failed'; end if;
    counts:=reply_body::jsonb;
    sent_count:=(counts->>'sent')::integer;
    failed_count:=(counts->>'failed')::integer;
    held_count:=(counts->>'held')::integer;
    if sent_count is distinct from picked_count or failed_count is distinct from 0
       or held_count is distinct from 0 then raise exception 'invite batch incomplete'; end if;
    -- Verify only aggregate completion; no recipient or response stored.
    if (select count(*) from public.fam_alumni_import_20261222 i
      where i.invite_batch_id=picked_batch and i.invite_sent_at is not null
        and i.auth_user_id is not null and i.invite_last_error is null) <> picked_count then
      raise exception 'invite ledger incomplete';
    end if;
  exception when others then
    -- Deliberately suppress raw network/response errors; stop rather than retry.
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return 0;
  end;
  if control.mode='pilot' then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
  end if;
  return sent_count;
end
$function$;
revoke all on function fam_private.dispatch_alumni_invites(),
 fam_private.send_queued_alumni_invites() from public,anon,authenticated,service_role;
do $check$
begin
  if exists (select 1 from pg_proc p where p.oid in
      ('fam_private.dispatch_alumni_invites()'::regprocedure,
       'fam_private.send_queued_alumni_invites()'::regprocedure,
       'fam_private.alumni_invite_http_acl_safe()'::regprocedure)
    and (pg_get_userbyid(p.proowner)<>'postgres' or p.prosecdef
      or has_function_privilege('anon',p.oid,'EXECUTE')
      or has_function_privilege('authenticated',p.oid,'EXECUTE')
      or has_function_privilege('service_role',p.oid,'EXECUTE'))) then
    raise exception 'Unexpected private invitation function privileges';
  end if;
end
$check$;
commit;
