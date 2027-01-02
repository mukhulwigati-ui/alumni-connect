-- DRAFT ONLY: candidate's bounded, invocation-scoped directory read.
-- No production migration; existing RLS remains authoritative.
begin;
create function fam_private.web_konsul_key(value text) returns text
language sql immutable security invoker set search_path='' as $$
 select case when k is null or k in ('','-','belum diisi','tidak diketahui') then null else k end
 from (select btrim(regexp_replace(btrim(regexp_replace(lower(coalesce(value,'')),'[[:space:]]+',' ','g')),'^(kabupaten|kab[.]?)[[:space:]]+','')) k) q;
$$;
revoke all on function fam_private.web_konsul_key(text) from public,anon,authenticated;
grant execute on function fam_private.web_konsul_key(text) to authenticated;

create function public.fam_web_konsul_groups(sid uuid, search_term text default '', page_offset integer default 0)
returns table(city_key text,total bigint,own boolean)
language plpgsql stable security invoker set search_path='' as $$
declare own_key text;
begin
 if not public.is_approved_member(sid) then raise exception 'Forbidden' using errcode='42501';end if;
 if char_length(coalesce(search_term,''))>80 or page_offset<0 or page_offset>20000 then raise exception 'Invalid paging' using errcode='22023';end if;
 select fam_private.web_konsul_key(m.city) into own_key from public.memberships m where m.school_id=sid and m.user_id=auth.uid() and m.status='approved';
 return query
 select q.k,count(*),coalesce(q.k=own_key,false) from (
   select fam_private.web_konsul_key(m.city) k from public.memberships m where m.school_id=sid and m.status='approved'
 ) q where q.k is not null and position(lower(coalesce(search_term,'')) in q.k)>0
 group by q.k order by coalesce(q.k=own_key,false) desc,q.k limit 21 offset page_offset;
end;
$$;
create function public.fam_web_konsul_members(sid uuid, city_key text, page_offset integer default 0)
returns table(user_id uuid,display_name text,city text,profession text,graduation_year integer,cohort_number integer,mention_handle text)
language plpgsql stable security invoker set search_path='' as $$
begin
 if not public.is_approved_member(sid) then raise exception 'Forbidden' using errcode='42501';end if;
 if city_key is null or char_length(city_key)>100 or page_offset<0 or page_offset>20000 then raise exception 'Invalid paging' using errcode='22023';end if;
 return query select m.user_id,m.display_name::text,m.city::text,m.profession::text,m.graduation_year,m.cohort_number,m.mention_handle::text
 from public.memberships m where m.school_id=sid and m.status='approved' and fam_private.web_konsul_key(m.city)=city_key
 order by lower(m.display_name),m.user_id limit 21 offset page_offset;
end;
$$;
create function public.fam_web_konsul_posts(sid uuid, city_key text, kind text,before_time timestamptz default null,before_id uuid default null)
returns table(id uuid,body text,author_id uuid,display_name text,created_at timestamptz,photo_attached boolean,is_public boolean,is_repost boolean)
language plpgsql stable security invoker set search_path='' as $$
begin
 if not public.is_approved_member(sid) then raise exception 'Forbidden' using errcode='42501';end if;
 if city_key is null or char_length(city_key)>100 or kind is null or kind not in ('discussion','agenda','umkm') or (before_time is null)<>(before_id is null) then raise exception 'Invalid view' using errcode='22023';end if;
 return query select p.id,p.body,p.author_id,m.display_name::text,p.created_at,p.photo_attached,p.is_public,p.is_repost
 from public.posts p join public.memberships m on m.school_id=p.school_id and m.user_id=p.author_id
 where p.school_id=sid and m.status='approved' and fam_private.web_konsul_key(m.city)=city_key
 and (kind='discussion' or (kind='umkm' and p.body like '[UMKM FAM]%') or (kind='agenda' and (p.body ilike '%agenda%' or p.body ilike '%reuni%' or p.body ilike '%silaturahmi%' or p.body ilike '%kopdar%')))
 and (before_time is null or (p.created_at,p.id)<(before_time,before_id))
 order by p.created_at desc,p.id desc limit 20;
end;
$$;
revoke all on function public.fam_web_konsul_groups(uuid,text,integer),public.fam_web_konsul_members(uuid,text,integer),public.fam_web_konsul_posts(uuid,text,text,timestamptz,uuid) from public,anon,authenticated;
grant execute on function public.fam_web_konsul_groups(uuid,text,integer),public.fam_web_konsul_members(uuid,text,integer),public.fam_web_konsul_posts(uuid,text,text,timestamptz,uuid) to authenticated;
commit;
