-- Alerts on Android: the list of phones takes them beside iPhones, and the sender is told which
-- is which. No row changes, and an iPhone registers, gets its pushes and leaves as before.

-- Google names a phone by an id whose capitals count. What it looks like is Google's to change,
-- so it may be any letters and signs that mean nothing in an address or a list.
alter table public.push_devices
  drop constraint push_devices_token_format,
  drop constraint push_devices_platform,
  add constraint push_devices_platform check (platform in ('ios', 'android')),
  add constraint push_devices_token_format check (
    case platform when 'ios' then token ~ '^[0-9a-f]{32,200}$' else token ~ '^[A-Za-z0-9_:.~+/=-]+$' and char_length(token) between 16 and 2000 end
  );

-- One function with a platform, not two of a name: a call that fits both is refused.
drop function public.register_push_device(text, text, text);

-- A phone's token moves with whoever is signed in on it.
create function public.register_push_device(
  p_token text, p_environment text default 'production', p_app_version text default null, p_platform text default 'ios'
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  insert into public.push_devices (token, user_id, platform, environment, app_version)
  values (case when p_platform = 'ios' then lower(p_token) else p_token end, auth.uid(), p_platform, p_environment, p_app_version)
  on conflict (token) do update set
    user_id = excluded.user_id,
    platform = excluded.platform,
    environment = excluded.environment,
    app_version = excluded.app_version,
    updated_at = now();
  -- Keep the 10 most recently seen devices.
  delete from public.push_devices
  where user_id = auth.uid()
    and token not in (
      select token from public.push_devices where user_id = auth.uid() order by updated_at desc limit 10
    );
end;
$$;

revoke execute on function public.register_push_device(text, text, text, text) from public, anon;
grant execute on function public.register_push_device(text, text, text, text) to authenticated;

create or replace function public.unregister_push_device(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.push_devices
  where token = case when platform = 'ios' then lower(p_token) else p_token end and user_id = auth.uid();
$$;

create or replace function public.claim_notification_deliveries(p_limit int default 200)
returns table (
  notification jsonb,
  email text,
  settings jsonb,
  filter_profanity boolean,
  unread int,
  devices jsonb,
  retry jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.notifications o set delivered_at = now()
  where o.delivered_at is null and o.created_at < now() - interval '2 days';

  return query
  with claimed as (
    update public.notifications n set delivered_at = now()
    where n.id in (
      select w.id from public.notifications w
      where w.delivered_at is null
        and not exists (
          select 1 from app.notification_retries r
          where r.notification_id = w.id and r.retry_at > now()
        )
      order by w.created_at
      limit greatest(1, least(p_limit, 500))
      for update of w skip locked
    )
    returning n.*
  )
  select
    to_jsonb(c.*),
    u.email::text,
    jsonb_build_object('notify', coalesce(s.notify, '{}'::jsonb), 'time_zone', s.time_zone),
    coalesce(p.filter_profanity, true),
    (select count(*)::int from public.notifications x where x.user_id = c.user_id and x.read_at is null),
    coalesce(
      (select jsonb_agg(jsonb_build_object('token', d.token, 'environment', d.environment, 'platform', d.platform))
       from public.push_devices d
       where d.user_id = c.user_id
         -- iPhone apps from before messages existed have nowhere to open one. Android's has had them all along.
         and (not app.is_message_kind(c.kind) or d.platform <> 'ios' or app.app_has_messages(d.app_version))),
      '[]'::jsonb
    ),
    (select jsonb_build_object('attempts', r.attempts, 'email', r.email, 'push', to_jsonb(r.push_tokens))
     from app.notification_retries r where r.notification_id = c.id)
  from claimed c
  join auth.users u on u.id = c.user_id
  left join public.profiles p on p.id = c.user_id
  left join public.user_settings s on s.user_id = c.user_id;
end;
$$;
