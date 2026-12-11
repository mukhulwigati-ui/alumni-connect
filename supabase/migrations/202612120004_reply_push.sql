create extension if not exists pg_net with schema extensions;

create or replace function public.dispatch_reply_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  webhook_secret text;
  device record;
begin
  select decrypted_secret into webhook_secret
  from vault.decrypted_secrets
  where name = 'push_webhook_secret'
  limit 1;

  if webhook_secret is null then
    return new;
  end if;

  for device in
    select d.token from public.push_devices d
    where d.user_id = new.recipient_id
      and exists (
        select 1 from public.memberships m
        where m.user_id = d.user_id
          and m.school_id = '7612b62c-9db4-46a8-8fb2-77be080e25d1'::uuid
          and m.status = 'approved'
      )
  loop
    perform net.http_post(
      url := 'https://fam-media-api.mukhulwigati.workers.dev/push/send',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || webhook_secret
      ),
      body := jsonb_build_object('token', device.token),
      timeout_milliseconds := 10000
    );
  end loop;
  return new;
exception when others then
  raise warning 'Reply push enqueue failed';
  return new;
end;
$$;

revoke all on function public.dispatch_reply_push() from public, anon, authenticated;

drop trigger if exists dispatch_reply_push on public.reply_notifications;
create trigger dispatch_reply_push
after insert on public.reply_notifications
for each row execute function public.dispatch_reply_push();
