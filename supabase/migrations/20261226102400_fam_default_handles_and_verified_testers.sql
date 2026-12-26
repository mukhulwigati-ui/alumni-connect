-- Generate default handles at membership creation; never rename existing members.
-- The separate test-member allowlist is private and is populated by the operator.
begin;

create function fam_private.default_member_handle() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  base text;
  candidate text;
  suffix text;
  n bigint := 0;
begin
  -- Preserve an explicit handle from a trusted import.
  if new.mention_handle is not null then return new; end if;
  base := left(regexp_replace(lower((regexp_split_to_array(
    regexp_replace(coalesce(new.display_name, ''), '^[[:space:]]+|[[:space:]]+$', '', 'g'),
    '[[:space:]]+'))[1]), '[^a-z0-9]', '', 'g'), 30);
  if base is null or base = '' then base := 'anggota'; end if;
  if char_length(base) < 3 then n := 1; end if;

  -- Serialize automatic allocation inside a school, including hidden pending rows.
  -- The existing unique index remains authoritative for all insert/edit paths.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'fam.membership.handle:' || new.school_id::text, 0));
  loop
    suffix := case when n = 0 then ''
      else lpad(n::text, greatest(char_length(n::text), 3 - char_length(base)), '0') end;
    candidate := left(base, 30 - char_length(suffix)) || suffix;
    exit when not exists (
      select 1 from public.memberships m
      where m.school_id = new.school_id and m.mention_handle = candidate
    );
    n := n + 1;
  end loop;
  new.mention_handle := candidate;
  return new;
end;
$$;
revoke all on function fam_private.default_member_handle() from public, anon, authenticated;
alter table public.memberships alter column mention_handle drop default;
create trigger fam_default_member_handle before insert on public.memberships
for each row execute function fam_private.default_member_handle();

-- Only an operator-managed, exact email match to a confirmed Supabase account
-- qualifies. Do not put real tester email addresses in repository migrations.
create table fam_private.fam_play_testers (
  email text primary key check (email = lower(btrim(email)) and position('@' in email) > 1)
);
alter table fam_private.fam_play_testers enable row level security;
revoke all on table fam_private.fam_play_testers from public, anon, authenticated;

create function fam_private.is_verified_play_tester() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.users u
    join fam_private.fam_play_testers t on t.email = lower(btrim(u.email))
    where u.id = auth.uid() and u.email_confirmed_at is not null
  );
$$;
revoke all on function fam_private.is_verified_play_tester() from public, anon, authenticated;
grant execute on function fam_private.is_verified_play_tester() to authenticated;

create function fam_private.auto_approve_play_tester() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
    and new.user_id = auth.uid() and new.status = 'pending'
    and fam_private.is_verified_play_tester() then
    new.status := 'approved';
  end if;
  return new;
end;
$$;
revoke all on function fam_private.auto_approve_play_tester() from public, anon, authenticated;
create trigger fam_auto_approve_play_tester before insert on public.memberships
for each row execute function fam_private.auto_approve_play_tester();

-- WITH CHECK sees the post-trigger row. The client still has no INSERT or UPDATE
-- grant on status, and existing role/access policies remain unchanged.
alter policy membership_apply on public.memberships with check (
  user_id = (select auth.uid()) and (
    status = 'pending' or (
      status = 'approved'
      and school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
      and (select fam_private.is_verified_play_tester())
    )
  )
);
commit;
