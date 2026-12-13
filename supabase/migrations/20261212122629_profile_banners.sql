-- Reuse the private profile image bucket and its validated image types and size limit.
create policy fam_banner_read on storage.objects for select to authenticated using (
  bucket_id = 'fam-avatars' and exists (
    select 1 from public.memberships m
    where m.school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1' and m.status = 'approved'
      and storage.objects.name = m.user_id::text || '/banner'
      and fam_private.is_approved_member(m.school_id)
  )
);

create policy fam_banner_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'fam-avatars'
    and name = (select auth.uid())::text || '/banner'
    and fam_private.is_approved_member('7612b62c-9db4-46a8-8fb2-77be080e25d1')
);

create policy fam_banner_update on storage.objects for update to authenticated using (
  bucket_id = 'fam-avatars'
    and name = (select auth.uid())::text || '/banner'
    and fam_private.is_approved_member('7612b62c-9db4-46a8-8fb2-77be080e25d1')
) with check (
  bucket_id = 'fam-avatars'
    and name = (select auth.uid())::text || '/banner'
    and fam_private.is_approved_member('7612b62c-9db4-46a8-8fb2-77be080e25d1')
);
