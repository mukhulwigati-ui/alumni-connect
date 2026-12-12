begin;
create index fam_reports_open_school_idx on public.fam_reports(school_id, created_at, id)
where resolved_at is null;

create function fam_private.dashboard(sid uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not public.fam_is_admin(sid) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'approved', (select count(*) from public.memberships m where m.school_id = sid and m.status = 'approved'),
    'pending', (select count(*) from public.memberships m where m.school_id = sid and m.status = 'pending'),
    'posts_7d', (select count(*) from public.posts p where p.school_id = sid
                  and p.created_at >= statement_timestamp() - interval '7 days'),
    'comments_7d', (select count(*) from public.post_comments c join public.posts p on p.id = c.post_id
                     where p.school_id = sid and c.created_at >= statement_timestamp() - interval '7 days'),
    'open_reports', (select count(*) from public.fam_reports r where r.school_id = sid and r.resolved_at is null),
    'announcements', (select count(*) from public.fam_announcements a where a.school_id = sid),
    'upcoming_events', (select count(*) from public.alumni_events e where e.school_id = sid and e.starts_at >= statement_timestamp())
  ) into result;
  return result;
end;
$$;
revoke all on function fam_private.dashboard(uuid) from public, anon, authenticated;
grant execute on function fam_private.dashboard(uuid) to authenticated;

create function public.fam_dashboard(sid uuid) returns jsonb
language sql stable set search_path = '' as $$ select fam_private.dashboard(sid); $$;
revoke all on function public.fam_dashboard(uuid) from public, anon, authenticated;
grant execute on function public.fam_dashboard(uuid) to authenticated;
commit;
