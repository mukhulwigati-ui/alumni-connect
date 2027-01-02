-- Candidate-only invoker search on existing member RLS; no unrestricted roster.
create or replace function public.fam_web_mention_search(sid uuid, query_text text)
returns table(display_name text, mention_handle text)
language sql stable security invoker set search_path='' as $$
 select m.display_name,m.mention_handle from public.memberships m
 where sid='7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
   and public.is_approved_member(sid) and m.school_id=sid and m.status='approved'
   and m.user_id<>auth.uid()
   and char_length(trim(query_text)) between 2 and 40
   and trim(query_text) ~ '^[[:alnum:]_ ]+$'
   and (strpos(lower(m.display_name),lower(trim(query_text)))>0
        or strpos(m.mention_handle,lower(trim(query_text)))>0)
 order by m.display_name,m.mention_handle limit 20;
$$;
revoke all on function public.fam_web_mention_search(uuid,text) from public,anon;
grant execute on function public.fam_web_mention_search(uuid,text) to authenticated;
