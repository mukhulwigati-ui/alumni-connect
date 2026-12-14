-- Run with psql in a disposable database with the project migrations applied.
-- This synthetic benchmark is intentionally outside routine CI.
begin;
create temp table benchmark_alumni as
  select gen_random_uuid() id, n from generate_series(1,10000) n;
insert into auth.users(id)
select id from benchmark_alumni;
insert into public.memberships(school_id,user_id,display_name,status)
select '7612b62c-9db4-46a8-8fb2-77be080e25d1',id,'Synthetic '||n,'approved'
from benchmark_alumni;
insert into public.posts(school_id,author_id,body,created_at)
select '7612b62c-9db4-46a8-8fb2-77be080e25d1',id,'Synthetic '||n||'-'||p,
       now()-n*interval '1 second'
from benchmark_alumni cross join generate_series(1,3) p;
analyze public.posts;
analyze public.memberships;
select id as viewer from benchmark_alumni where n=1 \gset
select created_at as cursor_time,id as cursor_id
from public.posts
where school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'
order by created_at desc,id desc offset 14998 limit 1 \gset
set local role authenticated;
select set_config('request.jwt.claim.sub', :'viewer',true) is not null as viewer_selected;
with old_page as (
  select id,created_at from public.posts
  where school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'
    and (created_at < :'cursor_time' or (created_at = :'cursor_time' and id < :'cursor_id'))
  order by created_at desc,id desc limit 30
), new_page as (
  select id,created_at from public.posts
  where school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'
    and created_at <= :'cursor_time'
    and (created_at < :'cursor_time' or (created_at = :'cursor_time' and id < :'cursor_id'))
  order by created_at desc,id desc limit 30
)
select (select array_agg(id order by created_at desc,id desc) from old_page)
       = (select array_agg(id order by created_at desc,id desc) from new_page) as same_ordered_page,
       exists(select 1 from new_page where created_at = :'cursor_time') as includes_timestamp_tie
\gset
\if :same_ordered_page
\else
  \warn 'Feed seek changed the page contents'
    select 1 / 0;
\endif
\if :includes_timestamp_tie
\else
  \warn 'The benchmark did not cover a timestamp tie'
    select 1 / 0;
\endif
explain (analyze,buffers,summary)
select id,body,created_at,author_id,school_id from public.posts
where school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'
  and (created_at < :'cursor_time' or (created_at = :'cursor_time' and id < :'cursor_id'))
order by created_at desc,id desc limit 30;
explain (analyze,buffers,summary)
select id,body,created_at,author_id,school_id from public.posts
where school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'
  and created_at <= :'cursor_time'
  and (created_at < :'cursor_time' or (created_at = :'cursor_time' and id < :'cursor_id'))
order by created_at desc,id desc limit 30;
rollback;
