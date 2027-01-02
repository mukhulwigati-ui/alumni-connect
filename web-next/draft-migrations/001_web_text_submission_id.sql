-- DRAFT ONLY: deliberately outside supabase/migrations. No production action.
-- Existing posts preserve server-generated IDs and all existing RLS.
-- New nullable key records an idempotent web submission, scoped to its author.
begin;
alter table public.posts add column web_submission_id uuid;
create unique index posts_web_submission_unique on public.posts(author_id,web_submission_id)
  where web_submission_id is not null;
grant insert(web_submission_id) on public.posts to authenticated;
commit;
