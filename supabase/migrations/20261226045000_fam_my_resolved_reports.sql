-- Read-only dashboard drill-down, limited to the caller's own resolved post
-- reports in the same approved school, matching management_summary's 7-day metric.
begin;
create function fam_private.my_resolved_reports(sid uuid, page_offset integer default 0)
returns table(id bigint, post_id uuid, reason text, resolved_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
  if not fam_private.can_moderate(sid) then
    raise exception 'Forbidden' using errcode='42501';
  end if;
  return query
    select r.id,r.post_id,r.reason,r.resolved_at
    from public.fam_reports r
    join public.posts p on p.id=r.post_id and p.school_id=r.school_id
    where r.school_id=sid and r.resolved_by=auth.uid()
      and r.resolved_at>=statement_timestamp()-interval '7 days'
    order by r.resolved_at desc,r.id desc
    limit 30 offset greatest(coalesce(page_offset,0),0);
end;
$$;
create function public.fam_my_resolved_reports(sid uuid,page_offset integer default 0)
returns table(id bigint,post_id uuid,reason text,resolved_at timestamptz)
language sql stable security invoker set search_path='' as $$
  select * from fam_private.my_resolved_reports(sid,page_offset);
$$;
revoke all on function fam_private.my_resolved_reports(uuid,integer),public.fam_my_resolved_reports(uuid,integer)
  from public,anon,authenticated;
grant execute on function fam_private.my_resolved_reports(uuid,integer),public.fam_my_resolved_reports(uuid,integer)
  to authenticated;
commit;
