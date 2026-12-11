create table if not exists public.push_devices (
  token text primary key check (char_length(token) between 1 and 4096),
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  updated_at timestamptz not null default now()
);
alter table public.push_devices enable row level security;
revoke all on public.push_devices from anon, authenticated;
grant select, delete on public.push_devices to authenticated;
grant insert(token) on public.push_devices to authenticated;
create policy push_devices_read_own on public.push_devices for select to authenticated using (user_id=auth.uid());
create policy push_devices_delete_own on public.push_devices for delete to authenticated using (user_id=auth.uid());
create policy push_devices_insert_own on public.push_devices for insert to authenticated with check (user_id=auth.uid() and exists (select 1 from public.memberships m where m.user_id=auth.uid() and m.status='approved' and m.school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1'));
create index if not exists push_devices_user_idx on public.push_devices(user_id);
