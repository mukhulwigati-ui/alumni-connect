begin;
insert into public.schools (name) select 'FAM (Forum Alumni Al Muttaqin) - Pondok Pesantren Al Muttaqin, Jepara' where not exists (select 1 from public.schools where name = 'FAM (Forum Alumni Al Muttaqin) - Pondok Pesantren Al Muttaqin, Jepara');
create index if not exists memberships_directory_idx on public.memberships (school_id, status, display_name, user_id);
commit;
