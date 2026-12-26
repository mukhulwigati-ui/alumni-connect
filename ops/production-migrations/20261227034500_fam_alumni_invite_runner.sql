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


do $check$
begin
  if exists(select 1 from cron.job where command ilike '%dispatch_alumni_invites%') then
    raise exception 'Unschedule old dispatcher before migration';
  end if;
end
$check$;
-- Dedicated private schema; do not change existing fam_private usage.
create schema fam_invite_runner_private authorization postgres;
revoke all on schema fam_invite_runner_private from public,anon,authenticated,service_role;
-- Remove the legacy credential-bearing transport; old invocations are inert.
create or replace function fam_private.dispatch_alumni_invites()
returns integer language sql security invoker set search_path to ''
as $disabled$ select 0; $disabled$;
create or replace function fam_invite_runner_private.claim_alumni_invite_batch()
returns uuid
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
  select * into control from fam_private.alumni_invite_control where singleton=true for update;
  if not found or control.mode='disabled' then return null; end if;

  if control.enabled_at is null or exists (
    select 1 from public.fam_alumni_import_20261222 i
      where (i.invite_last_error in ('queued','sending')
        and (i.invite_attempted_at is null or i.invite_attempted_at <= now()-interval '5 minutes'))
      or (i.invite_attempted_at >= control.enabled_at and
        ((i.invite_last_error is not null and i.invite_last_error not in ('queued','sending'))
         or (i.invite_sent_at is null and i.invite_last_error is null)))
  ) then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return null;
  end if;
  -- Never overlap asynchronous batches, even if a cron tick is concurrent.
  if exists (select 1 from public.fam_alumni_import_20261222
      where invite_last_error in ('queued','sending')) then return null; end if;

  select count(*)::integer into recent_hour from public.fam_alumni_import_20261222
    where invite_attempted_at > now()-interval '1 hour';
  select count(*)::integer into recent_day from public.fam_alumni_import_20261222
    where invite_attempted_at > now()-interval '24 hours';
  select count(*)::integer into calendar_day from public.fam_alumni_import_20261222
    where invite_attempted_at >= (date_trunc('day',now() at time zone 'Asia/Jakarta') at time zone 'Asia/Jakarta');
  -- Count attempts, not only confirmed sends, and reserve ordinary auth capacity.
  batch_limit := least(4,24-recent_hour,280-recent_day,280-calendar_day);
  if control.mode='pilot' then batch_limit := least(batch_limit,1); end if;
  if batch_limit <= 0 then return null; end if;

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
    return null;
  end if;

  update public.fam_alumni_import_20261222
    set invite_attempted_at=now(),
        invite_batch_id=batch_id,
        invite_attempt_count=invite_attempt_count+1,
        invite_last_error='queued'
    where source_row=any(picked);
  -- Commit before the separate runner prepares and sends this UUID.
  return batch_id;
end
$function$;


-- In-memory credentials returned only to the trusted postgres runner.
-- No recipient rows, credentials in arguments, public RPC or network dispatch.
create or replace function fam_invite_runner_private.prepare_alumni_invite_batch(bid uuid)
returns jsonb language plpgsql stable security invoker set search_path to ''
as $function$
declare
  control fam_private.alumni_invite_control%rowtype;
  total integer;
  valid boolean;
  invite_token text;
  gateway_jwt text;
begin
  select * into control from fam_private.alumni_invite_control where singleton=true;
  if not found or control.mode='disabled' or control.enabled_at is null or bid is null then return null; end if;
  select count(*)::integer,
    bool_and(i.invite_batch_id=bid and i.invite_batch_id is not null
      and i.invite_attempted_at is not null and i.invite_attempted_at>=control.enabled_at
      and i.invite_attempted_at>now()-interval '5 minutes'
      and i.invite_last_error='queued' and i.state='ready'
      and i.invite_attempt_count=1 and i.invite_sent_at is null and i.auth_user_id is null
      and i.email is not null and trim(i.email)<>''
      and (control.mode='bulk' or i.source_row=control.pilot_source_row)
      and not exists(select 1 from auth.users u where lower(trim(u.email))=lower(trim(i.email))))
    into total,valid from public.fam_alumni_import_20261222 i
    where i.invite_batch_id=bid or i.invite_last_error in ('queued','sending');
  if total<1 or total>4 or (control.mode='pilot' and total<>1) or not coalesce(valid,false)
    or exists(select 1 from public.fam_alumni_import_20261222 i
      where i.invite_attempted_at>=control.enabled_at and
        ((i.invite_last_error is not null and i.invite_last_error not in ('queued','sending'))
          or (i.invite_sent_at is null and i.invite_last_error is null))) then return null; end if;
  select decrypted_secret into invite_token from vault.decrypted_secrets where name='fam_alumni_invite_job_token';
  select decrypted_secret into gateway_jwt from vault.decrypted_secrets where name='fam_alumni_invite_gateway_jwt';
  if invite_token is null or gateway_jwt is null then return null; end if;
  return jsonb_build_object('count',total,'invite_token',invite_token,'gateway_jwt',gateway_jwt);
end
$function$;

create or replace function fam_invite_runner_private.complete_alumni_invite_batch(bid uuid, expected integer)
returns boolean language plpgsql security invoker set search_path to ''
as $function$
declare
  control fam_private.alumni_invite_control%rowtype;
  total integer;
  success integer;
begin
  select * into control from fam_private.alumni_invite_control where singleton=true for update;
  if not found or bid is null or expected is null or expected not between 1 and 4 then return false; end if;
  select count(*)::integer,count(*) filter(where invite_sent_at is not null
    and invite_attempt_count=1 and auth_user_id is not null and invite_last_error is null)::integer
    into total,success from public.fam_alumni_import_20261222 where invite_batch_id=bid;
  if total<>expected or success<>expected then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return false;
  end if;
  if control.mode='pilot' then update fam_private.alumni_invite_control
     set mode='disabled',updated_at=now() where singleton=true; end if;
  return true;
end
$function$;

revoke all on function fam_private.dispatch_alumni_invites(),
 fam_invite_runner_private.claim_alumni_invite_batch(),
 fam_invite_runner_private.prepare_alumni_invite_batch(uuid),
 fam_invite_runner_private.complete_alumni_invite_batch(uuid,integer)
 from public,anon,authenticated,service_role;
do $check$
begin
  if not exists(select 1 from pg_namespace where nspname='fam_invite_runner_private'
    and pg_get_userbyid(nspowner)='postgres')
    or exists(select 1 from (values ('anon'),('authenticated'),('service_role')) as api(role_name)
      where has_schema_privilege(api.role_name,'fam_invite_runner_private','USAGE')
        or has_schema_privilege(api.role_name,'fam_invite_runner_private','CREATE')
        or has_schema_privilege(api.role_name,'fam_invite_runner_private','USAGE WITH GRANT OPTION')
        or has_schema_privilege(api.role_name,'fam_invite_runner_private','CREATE WITH GRANT OPTION'))
    or exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname<>'fam_invite_runner_private'
        and p.prosrc ilike '%fam_invite_runner_private.%'
        and (has_function_privilege('anon',p.oid,'EXECUTE')
          or has_function_privilege('authenticated',p.oid,'EXECUTE')
          or has_function_privilege('service_role',p.oid,'EXECUTE')))
    or exists (select 1 from pg_proc p where p.oid in
      ('fam_private.dispatch_alumni_invites()'::regprocedure,
       'fam_invite_runner_private.claim_alumni_invite_batch()'::regprocedure,
       'fam_invite_runner_private.prepare_alumni_invite_batch(uuid)'::regprocedure,
       'fam_invite_runner_private.complete_alumni_invite_batch(uuid,integer)'::regprocedure)
    and (pg_get_userbyid(p.proowner)<>'postgres' or p.prosecdef
      or has_function_privilege('anon',p.oid,'EXECUTE')
      or has_function_privilege('authenticated',p.oid,'EXECUTE')
      or has_function_privilege('service_role',p.oid,'EXECUTE'))) then
    raise exception 'Unexpected private invitation function privileges';
  end if;
end
$check$;
commit;
