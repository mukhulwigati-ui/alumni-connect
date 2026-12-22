alter table public.fam_alumni_import_20261222
  add column if not exists invite_sent_at timestamptz,
  add column if not exists invite_attempt_count integer not null default 0 check (invite_attempt_count >= 0),
  add column if not exists invite_last_error text;
create unique index if not exists fam_alumni_import_ready_email_unique
  on public.fam_alumni_import_20261222 (lower(email)) where state='ready';

-- Only a session whose verified email matches an eligible import row can claim it.
-- The caller supplies no email, user id, school, privilege or profile data.
create or replace function fam_private.claim_imported_alumni()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller uuid := auth.uid();
  verified_email text;
  candidate public.fam_alumni_import_20261222%rowtype;
  fam_school constant uuid := '7612b62c-9db4-46a8-8fb2-77be080e25d1';
  inserted_user uuid;
begin
  if caller is null then return false; end if;
  select lower(trim(u.email)) into verified_email from auth.users u
    where u.id=caller and u.email_confirmed_at is not null and u.email is not null;
  if verified_email is null then return false; end if;
  if exists(select 1 from public.memberships m where m.school_id=fam_school and m.user_id=caller) then
    return false;
  end if;
  select s.* into candidate from public.fam_alumni_import_20261222 s
    where s.state='ready' and lower(s.email)=verified_email
    for update;
  if not found then return false; end if;
  insert into public.memberships (school_id,user_id,display_name,nickname,gender,cohort_number,status)
    values (fam_school,caller,candidate.display_name,candidate.nickname,candidate.gender,candidate.cohort_number,'approved')
    on conflict (school_id,user_id) do nothing
    returning user_id into inserted_user;
  if inserted_user is null then return false; end if;
  update public.fam_alumni_import_20261222
    set state='created',auth_user_id=caller,error_code=null
    where source_row=candidate.source_row and state='ready';
  return true;
end;
$$;
revoke all on function fam_private.claim_imported_alumni() from public, anon, authenticated;
grant execute on function fam_private.claim_imported_alumni() to authenticated;
create or replace function public.fam_claim_imported_alumni()
returns boolean
language sql
security invoker
set search_path = ''
as $$ select fam_private.claim_imported_alumni() $$;
revoke all on function public.fam_claim_imported_alumni() from public, anon, authenticated;
grant execute on function public.fam_claim_imported_alumni() to authenticated;
