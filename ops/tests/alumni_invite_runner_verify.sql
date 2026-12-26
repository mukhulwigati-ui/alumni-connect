do $test$
declare bid uuid; result jsonb; done boolean;
begin
  if fam_private.dispatch_alumni_invites()<>0 or fam_invite_runner_private.claim_alumni_invite_batch() is not null then
    raise exception 'disabled mode failure';
  end if;
  insert into public.fam_alumni_import_20261222(source_row,email,state)
    values (1,'one@example.invalid','ready'),(2,'two@example.invalid','ready'),
      (3,'three@example.invalid','ready'),(4,'four@example.invalid','ready'),
      (5,'five@example.invalid','ready'),(6,'existing@example.invalid','ready'),
      (7,'duplicate@example.invalid','duplicate'),(8,'review@example.invalid','review'),
      (9,'conflict@example.invalid','ready'),(10,'CONFLICT@example.invalid','ready');
  insert into auth.users(email) values ('existing@example.invalid');
  update fam_private.alumni_invite_control set mode='pilot',pilot_source_row=1,enabled_at=now();
  bid:=fam_invite_runner_private.claim_alumni_invite_batch();
  if bid is null or (select count(*) from public.fam_alumni_import_20261222 where invite_batch_id=bid)<>1 then
    raise exception 'pilot limit failure';
  end if;
  if fam_invite_runner_private.claim_alumni_invite_batch() is not null then raise exception 'overlap failure'; end if;
  result:=fam_invite_runner_private.prepare_alumni_invite_batch(bid);
  if (result->>'count')::integer is distinct from 1 then raise exception 'prepare failure'; end if;
  insert into auth.users(email) values ('one@example.invalid');
  if fam_invite_runner_private.prepare_alumni_invite_batch(bid) is not null then raise exception 'fresh auth failure'; end if;
  delete from auth.users where email='one@example.invalid';
  update public.fam_alumni_import_20261222 set invite_sent_at=now(),auth_user_id=gen_random_uuid(),invite_last_error=null where invite_batch_id=bid;
  done:=fam_invite_runner_private.complete_alumni_invite_batch(bid,1);
  if not done or (select mode from fam_private.alumni_invite_control)<>'disabled' then raise exception 'pilot completion failure'; end if;
  update fam_private.alumni_invite_control set mode='bulk',pilot_source_row=null,enabled_at=now();
  bid:=fam_invite_runner_private.claim_alumni_invite_batch();
  if bid is null or (select count(*) from public.fam_alumni_import_20261222 where invite_batch_id=bid)<>4 then raise exception 'bulk limit failure'; end if;
  if exists(select 1 from public.fam_alumni_import_20261222 where source_row>=6 and invite_attempt_count<>0) then raise exception 'ineligible row failure'; end if;
  update public.fam_alumni_import_20261222 set invite_attempted_at=now()-interval '6 minutes' where invite_batch_id=bid;
  bid:=fam_invite_runner_private.claim_alumni_invite_batch();
  if bid is not null or (select mode from fam_private.alumni_invite_control)<>'disabled' then raise exception 'stale queue failure'; end if;
  if fam_invite_runner_private.prepare_alumni_invite_batch((select invite_batch_id from public.fam_alumni_import_20261222 where source_row=2)) is not null then raise exception 'disabled prepare failure'; end if;
end
$test$;
do $limits$
begin
 if least(4,24-24,280-100,280-100)<>0 or least(4,24-23,280-100,280-100)<>1
  or least(4,24-0,280-280,280-100)<>0 or least(4,24-0,280-100,280-280)<>0 then raise exception 'quota math failure'; end if;
end
$limits$;
