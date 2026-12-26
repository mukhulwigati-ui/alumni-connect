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
  job_token text;
  gateway_jwt text;
begin
  select * into control from fam_private.alumni_invite_control where singleton=true for update;
  if not found or control.mode='disabled' then return 0; end if;

  -- This queue receives a scoped authentication header. Fail closed if the
  -- extension table grants ever regress, regardless of Data API exposure.
  if exists (
    select 1 from (values ('anon'),('authenticated')) as roles(role_name)
    cross join (values ('net.http_request_queue'),('net._http_response')) as tbl(table_name)
    where pg_catalog.has_any_column_privilege(roles.role_name,tbl.table_name,'SELECT')
       or pg_catalog.has_any_column_privilege(roles.role_name,tbl.table_name,'INSERT')
       or pg_catalog.has_any_column_privilege(roles.role_name,tbl.table_name,'UPDATE')
       or pg_catalog.has_table_privilege(roles.role_name,tbl.table_name,'DELETE')
       or pg_catalog.has_table_privilege(roles.role_name,tbl.table_name,'TRUNCATE')
  ) or control.enabled_at is null or exists (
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
  -- Never overlap asynchronous batches, even if a cron tick is concurrent.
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

  select decrypted_secret into job_token from vault.decrypted_secrets where name='fam_alumni_invite_job_token';
  select decrypted_secret into gateway_jwt from vault.decrypted_secrets where name='fam_alumni_invite_gateway_jwt';
  if job_token is null or gateway_jwt is null then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
    return 0;
  end if;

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
  if control.mode='pilot' then
    update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;
  end if;

  perform net.http_post(
    url := 'https://wkcqdolvkggokbpiyelc.supabase.co/functions/v1/fam-alumni-invite-dispatch',
    headers := jsonb_build_object('Authorization','Bearer '||gateway_jwt,'Content-Type','application/json','X-Fam-Invite-Token',job_token),
    body := jsonb_build_object('batch_id',batch_id),
    timeout_milliseconds := 120000
  );
  return cardinality(picked);
end
$function$;

revoke all on function fam_private.dispatch_alumni_invites() from public,anon,authenticated,service_role;
do $check$
begin
  if not exists (select 1 from pg_proc p where p.oid='fam_private.dispatch_alumni_invites()'::regprocedure
    and pg_get_userbyid(p.proowner)='postgres' and not p.prosecdef
    and not has_function_privilege('anon',p.oid,'EXECUTE')
    and not has_function_privilege('authenticated',p.oid,'EXECUTE')
    and not has_function_privilege('service_role',p.oid,'EXECUTE')) then
    raise exception 'Unexpected dispatch function privileges';
  end if;
end
$check$;
commit;
