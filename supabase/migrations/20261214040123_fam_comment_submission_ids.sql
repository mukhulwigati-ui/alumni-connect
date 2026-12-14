begin;

-- A client retries its own reply with the same UUID after a lost response.
-- Existing RLS still verifies the author, post visibility, and blocking rules.
grant insert (id) on public.post_comments to authenticated;

commit;
