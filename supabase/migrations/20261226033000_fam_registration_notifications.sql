-- Registration alerts are issued only for genuine, self-submitted new memberships.
-- No backfill: historical/administrative imports must not generate alerts.
begin;
create table public.fam_registration_notifications (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  applicant_id uuid not null,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  registration_status text not null check (registration_status in ('pending','approved')),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  foreign key (school_id, applicant_id) references public.memberships(school_id,user_id) on delete cascade,
  unique (school_id,applicant_id,recipient_id)
);
alter table public.fam_registration_notifications enable row level security;
revoke all on public.fam_registration_notifications from public,anon,authenticated;
-- Do not expose applicant identity in the notification feed. Pending list is
-- separately authorized by fam_pending and uses only necessary profile fields.
grant select (id,school_id,registration_status,created_at,read_at) on public.fam_registration_notifications to authenticated;
grant update (read_at) on public.fam_registration_notifications to authenticated;
create index fam_registration_notifications_recipient_idx on public.fam_registration_notifications (recipient_id,school_id,read_at,created_at desc);
create policy fam_registration_notifications_select on public.fam_registration_notifications for select to authenticated
 using (recipient_id=(select auth.uid()) and fam_private.fam_is_admin(school_id));
create policy fam_registration_notifications_read on public.fam_registration_notifications for update to authenticated
 using (recipient_id=(select auth.uid()) and fam_private.fam_is_admin(school_id))
 with check (recipient_id=(select auth.uid()) and fam_private.fam_is_admin(school_id));

create function fam_private.notify_fam_registration() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  -- Covers applications and verified alumni self-claims, not bulk operator inserts.
  if auth.uid() is distinct from new.user_id or new.status not in ('pending','approved') then
    return new;
  end if;
  insert into public.fam_registration_notifications(school_id,applicant_id,recipient_id,registration_status)
  select new.school_id,new.user_id,a.user_id,new.status
  from public.fam_admins a
  join public.memberships m on m.school_id=a.school_id and m.user_id=a.user_id
  where a.school_id=new.school_id and a.management_role in ('super_admin','admin')
    and m.status='approved' and a.user_id<>new.user_id
  on conflict (school_id,applicant_id,recipient_id) do nothing;
  return new;
end;
$$;
revoke all on function fam_private.notify_fam_registration() from public,anon,authenticated;
create trigger fam_notify_registration
after insert on public.memberships
for each row execute function fam_private.notify_fam_registration();

-- The established push dispatcher emits a generic private notification without
-- applicant identity. It catches send enqueue failures, retaining the in-app alert.
-- FCM devices are registered only for the FAM school; do not push across schools.
create trigger dispatch_fam_registration_push
after insert on public.fam_registration_notifications
for each row when (new.school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid)
execute function public.dispatch_reply_push();
commit;
