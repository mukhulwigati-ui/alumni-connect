-- DRAFT ONLY: owner edit/status compare-and-swap without passing private
-- contact/body in a query URL. Existing RLS and public-content check remain.
begin;
create function public.fam_web_update_promotion(sid uuid,pid uuid,expected_hash text,new_body text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare lines text[];
begin
 if auth.uid() is null or not public.is_approved_member(sid) then raise exception 'Forbidden' using errcode='42501';end if;
 if expected_hash is null or expected_hash !~ '^[0-9a-f]{64}$' or new_body is null or char_length(new_body)>2000 then return false;end if;
 lines:=string_to_array(new_body,chr(10));
 if cardinality(lines)<6 or lines[1]<>'[UMKM FAM]' or btrim(lines[2])='' or lines[3] not like 'Harga: _%'
 or lines[4] not in ('Kategori: Kuliner','Kategori: Busana','Kategori: Jasa','Kategori: Kesehatan','Kategori: Pendidikan','Kategori: Lainnya')
 or lines[5] not in ('Status: Tersedia','Status: Habis')
 or lines[cardinality(lines)] !~ '^WhatsApp: https://wa[.]me/[1-9][0-9]{7,14}$' then return false;end if;
 update public.posts p set body=new_body where p.id=pid and p.school_id=sid and p.author_id=auth.uid() and not p.is_repost and not p.is_public
 and p.body like '[UMKM FAM]%' and encode(pg_catalog.sha256(convert_to(p.body,'UTF8')),'hex')=expected_hash;
 return found;
end;
$$;
revoke all on function public.fam_web_update_promotion(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.fam_web_update_promotion(uuid,uuid,text,text) to authenticated;
commit;
