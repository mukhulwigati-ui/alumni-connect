begin;
create table public.schools (
 id uuid primary key default gen_random_uuid(),
 name text not null check (char_length(name) between 2 and 200),
 created_at timestamptz not null default now()
);
create table public.memberships (
 school_id uuid not null references public.schools on delete cascade,
 user_id uuid not null references auth.users on delete cascade,
 display_name text not null check (char_length(display_name) between 2 and 100),
 graduation_year integer check (graduation_year between 1900 and 2100),
 city text,
 profession text,
 status text not null default 'pending' check (status in ('pending','approved','rejected')),
 primary key (school_id,user_id)
);
create table public.posts (
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null,
 author_id uuid not null default auth.uid(),
 body text not null check (char_length(body) between 1 and 5000),
 created_at timestamptz not null default now(),
 foreign key (school_id,author_id) references public.memberships(school_id,user_id) on delete cascade
);
create index posts_school_time on public.posts(school_id,created_at desc);
alter table public.schools enable row level security;
alter table public.memberships enable row level security;
alter table public.posts enable row level security;
create function public.is_approved_member(target_school uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.memberships where school_id=target_school and user_id=auth.uid() and status='approved'); $$;
revoke all on function public.is_approved_member(uuid) from public;
grant execute on function public.is_approved_member(uuid) to authenticated;
revoke all on public.schools, public.memberships, public.posts from anon, authenticated;
grant select on public.schools, public.memberships, public.posts to authenticated;
grant insert (school_id,user_id,display_name,graduation_year,city,profession) on public.memberships to authenticated;
grant update (display_name,graduation_year,city,profession) on public.memberships to authenticated;
grant insert (school_id,body) on public.posts to authenticated;
grant update (body) on public.posts to authenticated;
grant delete on public.posts to authenticated;
create policy school_directory on public.schools for select to authenticated using (true);
create policy membership_read on public.memberships for select to authenticated using (user_id=auth.uid() or (status='approved' and public.is_approved_member(school_id)));
create policy membership_apply on public.memberships for insert to authenticated with check (user_id=auth.uid() and status='pending');
create policy membership_edit on public.memberships for update to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());
create policy posts_read on public.posts for select to authenticated using (public.is_approved_member(school_id));
create policy posts_create on public.posts for insert to authenticated with check (author_id=auth.uid() and public.is_approved_member(school_id));
create policy posts_edit on public.posts for update to authenticated using (author_id=auth.uid() and public.is_approved_member(school_id)) with check (author_id=auth.uid() and public.is_approved_member(school_id));
create policy posts_delete on public.posts for delete to authenticated using (author_id=auth.uid() and public.is_approved_member(school_id));
commit;
