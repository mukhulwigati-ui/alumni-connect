grant select(database_bytes,checked_at) on fam_private.quota_guard to authenticated;
alter policy quota_guard_read on fam_private.quota_guard using(singleton);
create or replace function public.fam_quota_dashboard(sid uuid) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare output jsonb;
begin
 if auth.uid() is null or not fam_private.fam_is_admin(sid) then raise exception 'Forbidden' using errcode='42501'; end if;
 select jsonb_build_object('database_bytes',database_bytes,'checked_at',checked_at,'mode',greatest(manual_mode,database_mode)) into output from fam_private.quota_guard where singleton;
 return output;
end;
$$;
revoke all on function public.fam_quota_dashboard(uuid) from public,anon;
grant execute on function public.fam_quota_dashboard(uuid) to authenticated;
