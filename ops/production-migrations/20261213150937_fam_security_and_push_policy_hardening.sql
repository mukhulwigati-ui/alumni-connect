revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
create index if not exists alumni_mentions_comment_post_idx on public.alumni_mentions(comment_id, post_id);
alter policy push_devices_read_own on public.push_devices using (user_id = (select auth.uid()));
alter policy push_devices_delete_own on public.push_devices using (user_id = (select auth.uid()));
alter policy push_devices_insert_own on public.push_devices with check (user_id = (select auth.uid()) and exists (select 1 from public.memberships m where m.user_id = (select auth.uid()) and m.status = 'approved' and m.school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid));
