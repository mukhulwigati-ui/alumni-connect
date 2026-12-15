begin;
CREATE OR REPLACE FUNCTION fam_private.set_media_quota_override(sid uuid, requested_mode integer, reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  caller uuid := auth.uid();
  explanation text := btrim(reason);
  previous integer;
  expiry timestamptz;
begin
  -- Media capacity is shared account-wide. Only an approved FAM super admin can set the floor.
  if caller is null or sid is distinct from '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
     or fam_private.management_role(sid) is distinct from 'super_admin' then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if requested_mode is null or requested_mode not in (0,2,3,4)
     or explanation is null or char_length(explanation) not between 8 and 240 then
    raise exception 'Invalid media override' using errcode = '22023';
  end if;
  expiry := case when requested_mode <> 0 then now() + interval '2 hours' end;
  select case when expires_at > now() then mode else 0 end into strict previous
    from fam_private.quota_media_override where singleton for update;
  update fam_private.quota_media_override
    set mode = requested_mode, expires_at = expiry where singleton;
  insert into fam_private.quota_media_override_audit(actor_id, previous_mode, mode, expires_at, reason)
    values(caller, previous, requested_mode, expiry, explanation);
end;
$function$;
CREATE OR REPLACE FUNCTION fam_private.sync_fam_application_notifications()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'UPDATE' then
    update public.fam_application_notifications
    set resolved_at = now()
    where school_id = new.school_id and applicant_id = new.user_id and resolved_at is null;
  else
    insert into public.fam_application_notifications(school_id, applicant_id, recipient_id, applicant_name)
    select new.school_id, new.user_id, admin.user_id, new.display_name
    from public.fam_admins admin
    join public.memberships verifier on verifier.school_id = admin.school_id and verifier.user_id = admin.user_id
    where admin.school_id = new.school_id and verifier.status = 'approved' and admin.management_role in ('super_admin','admin')
    on conflict do nothing;
  end if;
  return new;
end;
$function$;
commit;
