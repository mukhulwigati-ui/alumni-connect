create table public.fam_application_notifications (
  school_id uuid not null,
  applicant_id uuid not null,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  applicant_name text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  resolved_at timestamptz,
  primary key (school_id, applicant_id, recipient_id),
  foreign key (school_id, applicant_id)
    references public.memberships(school_id, user_id) on delete cascade
);

create index fam_application_notifications_inbox_idx
  on public.fam_application_notifications(recipient_id, school_id, created_at desc)
  where resolved_at is null;

alter table public.fam_application_notifications enable row level security;
revoke all on public.fam_application_notifications from public, anon, authenticated;
grant select on public.fam_application_notifications to authenticated;
grant update (read_at) on public.fam_application_notifications to authenticated;

create policy own_admin_application_read on public.fam_application_notifications
  for select to authenticated using (
    recipient_id = (select auth.uid()) and fam_private.fam_is_admin(school_id)
  );
create policy own_admin_application_mark_read on public.fam_application_notifications
  for update to authenticated using (
    recipient_id = (select auth.uid()) and fam_private.fam_is_admin(school_id)
  ) with check (
    recipient_id = (select auth.uid()) and fam_private.fam_is_admin(school_id)
  );

-- Populate the inbox for current applications before enabling device delivery.
insert into public.fam_application_notifications(school_id, applicant_id, recipient_id, applicant_name)
select applicant.school_id, applicant.user_id, admin.user_id, applicant.display_name
from public.memberships applicant
join public.fam_admins admin on admin.school_id = applicant.school_id
join public.memberships verifier on verifier.school_id = admin.school_id and verifier.user_id = admin.user_id
where applicant.status = 'pending' and verifier.status = 'approved'
on conflict do nothing;

create function fam_private.sync_fam_application_notifications()
returns trigger language plpgsql security definer set search_path = '' as $$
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
    where admin.school_id = new.school_id and verifier.status = 'approved'
    on conflict do nothing;
  end if;
  return new;
end;
$$;
revoke all on function fam_private.sync_fam_application_notifications() from public, anon, authenticated;

create trigger fam_application_inbox_insert after insert on public.memberships
for each row when (new.status = 'pending')
execute function fam_private.sync_fam_application_notifications();

create trigger fam_application_inbox_resolve after update of status on public.memberships
for each row when (old.status = 'pending' and new.status <> 'pending')
execute function fam_private.sync_fam_application_notifications();

-- The existing webhook only reads recipient_id and sends generic lock-screen text.
create trigger dispatch_fam_application_push after insert on public.fam_application_notifications
for each row execute function public.dispatch_reply_push();
