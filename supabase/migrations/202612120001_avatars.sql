insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('fam-avatars','fam-avatars',false,2097152,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
create policy fam_avatar_read on storage.objects for select to authenticated using (
 bucket_id='fam-avatars' and exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and m.status='approved')
);
create policy fam_avatar_insert on storage.objects for insert to authenticated with check (
 bucket_id='fam-avatars' and name=auth.uid()::text || '/avatar' and exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and m.status='approved')
);
create policy fam_avatar_update on storage.objects for update to authenticated using (
 bucket_id='fam-avatars' and name=auth.uid()::text || '/avatar'
) with check (
 bucket_id='fam-avatars' and name=auth.uid()::text || '/avatar' and exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.school_id='7612b62c-9db4-46a8-8fb2-77be080e25d1' and m.status='approved')
);
