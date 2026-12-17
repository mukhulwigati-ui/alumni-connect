CREATE OR REPLACE FUNCTION fam_private.read_card_jpeg(target uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select case when c.post_id is null then 'miss' else encode(c.jpeg,'base64') end
 from public.posts p left join fam_private.card_jpegs c on c.post_id=p.id
 where p.id=target and p.photo_attached and
 (exists(select 1 from fam_private.shareable_posts v where v.id=p.id)
  or fam_private.photo_preview_id(p.status_id)=p.id)
 and fam_private.effective_quota('database') < 3 and (
    fam_private.effective_quota('media_read') < 4
    or (
      -- Existing thumbnails only. Never initiate conversion or R2 reads here.
      c.post_id is not null
      and not exists (select 1 from fam_private.quota_media_override
        where singleton and expires_at > now() and mode >= 4)
      and exists (select 1 from fam_private.quota_metrics q
        where q.metric='worker_requests' and q.scope='media_read'
        and q.source='provider' and q.mode <= 1 and q.used between 0 and q.ceiling * .10
        and q.reset_at <= now() and q.reset_at > now() - interval '2 hours'
        and q.observed_at < q.reset_at and q.observed_at + q.max_age > now()
        and q.observed_at > now() - interval '3 hours')
      and exists (select 1 from fam_private.quota_metrics r
        where r.metric='r2_class_b' and r.scope='media_read' and not fam_private.quota_stale(r)
        and r.mode <= 1 and r.used is not null
        and greatest(r.used,r.reserved_total) < r.ceiling * .10
        and greatest(r.used,r.reserved_total) - r.used < 2000)
      and not exists (select 1 from fam_private.quota_metrics g
        where g.scope='media_read' and g.metric <> 'worker_requests'
        and (fam_private.quota_stale(g) or g.mode >= 4))
    )
 )
$function$
;