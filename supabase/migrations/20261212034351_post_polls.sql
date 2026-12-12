begin;
alter table public.posts add column poll_options text[], add column poll_closes_at timestamptz;
alter table public.posts add constraint posts_poll_shape check (
  (poll_options is null and poll_closes_at is null)
  or (poll_options is not null and poll_closes_at is not null and not is_repost
      and array_ndims(poll_options) = 1 and cardinality(poll_options) between 2 and 4
      and array_lower(poll_options, 1) = 1)
);
grant insert (poll_options, poll_closes_at) on public.posts to authenticated;

create function public.validate_poll() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.poll_options is not null and (
    new.poll_closes_at <= statement_timestamp()
    or new.poll_closes_at > statement_timestamp() + interval '8 days'
    or exists (
      select 1 from unnest(new.poll_options) o
      where o is null or char_length(btrim(o)) not between 1 and 60
    )
    or cardinality(new.poll_options) <> (
      select count(distinct lower(btrim(o))) from unnest(new.poll_options) o
    )
  ) then
    raise exception 'Invalid poll options or closing time' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function public.validate_poll() from public, anon, authenticated;
create trigger validate_poll before insert on public.posts
for each row execute function public.validate_poll();

create table public.post_poll_votes (
  post_id uuid not null references public.posts on delete cascade,
  voter_id uuid not null default auth.uid() references auth.users on delete cascade,
  choice integer not null check (choice between 1 and 4),
  primary key (post_id, voter_id)
);
alter table public.post_poll_votes enable row level security;
revoke all on public.post_poll_votes from public, anon, authenticated;
grant insert (post_id, choice) on public.post_poll_votes to authenticated;
create policy vote_open_poll on public.post_poll_votes for insert to authenticated
with check (voter_id = (select auth.uid()) and exists (
  select 1 from public.posts p where p.id = post_id
    and p.poll_closes_at > statement_timestamp() and choice <= cardinality(p.poll_options)
));

create schema if not exists fam_private;
grant usage on schema fam_private to authenticated;
create function fam_private.poll_results(ids uuid[])
returns table(post_id uuid, choice integer, total bigint, selected boolean)
language sql stable security definer set search_path = '' as $$
  select v.post_id, v.choice, count(*), bool_or(v.voter_id = auth.uid())
  from public.post_poll_votes v join public.posts p on p.id = v.post_id
  where cardinality(ids) between 1 and 30 and v.post_id = any(ids)
    and public.is_approved_member(p.school_id)
  group by v.post_id, v.choice;
$$;
revoke all on function fam_private.poll_results(uuid[]) from public, anon, authenticated;
grant execute on function fam_private.poll_results(uuid[]) to authenticated;

create function public.fam_poll_results(ids uuid[])
returns table(post_id uuid, choice integer, total bigint, selected boolean)
language sql stable set search_path = '' as $$
  select r.* from fam_private.poll_results(ids) r join public.posts p on p.id = r.post_id;
$$;
revoke all on function public.fam_poll_results(uuid[]) from public, anon, authenticated;
grant execute on function public.fam_poll_results(uuid[]) to authenticated;
commit;
