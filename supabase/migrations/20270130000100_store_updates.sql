-- App Store and TestFlight posts to the club's Discord channel, now run by the database's
-- scheduler (pg_cron) like the website's other jobs. They used to run on GitHub Actions'
-- 20-minute schedule, which never fired on this repository, so builds went unannounced.
--
-- Every 10 minutes the database wakes /api/v1/store-updates with the jobs' secret; the website
-- looks at the App Store and TestFlight and posts anything new. What the job needs lives in
-- app.config (server only):
--   store_updates_discord_webhook   the channel's webhook URL (anyone holding it can post there)
--   store_updates_asc_key_id / _asc_issuer_id / _asc_private_key   App Store Connect API key
--   store_updates_events            what to post (default "release,testflight"; add "review")
--   store_updates_state             what was already announced (JSON)
-- The webhook and key arrive from the repository's GitHub secrets through
-- /api/v1/store-updates/secrets (see docs/app-store-updates.md); nobody copies them by hand.

-- Where things stood when the GitHub timer stopped: 1.0.0 live, build 13 the last one testers
-- got (never announced, like 14). Starting here means the first run posts build 14 once, then
-- everything after it. Without this the first run would only remember and stay quiet.
insert into app.config (key, value)
values
  ('store_updates_url', 'https://bookworms.live/api/v1/store-updates'),
  ('store_updates_state', '{"release":"1.0.0","testflight":13}')
on conflict (key) do nothing;

-- Everything the job needs, in one call. Server key only.
create function public.store_updates_settings()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'webhook', (select value from app.config where key = 'store_updates_discord_webhook'),
    'ascKeyId', (select value from app.config where key = 'store_updates_asc_key_id'),
    'ascIssuerId', (select value from app.config where key = 'store_updates_asc_issuer_id'),
    'ascPrivateKey', (select value from app.config where key = 'store_updates_asc_private_key'),
    'events', (select value from app.config where key = 'store_updates_events'),
    'state', coalesce((select value::jsonb from app.config where key = 'store_updates_state'), '{}'::jsonb)
  );
$$;

-- Remembers what was announced, so nothing is posted twice.
create function public.save_store_updates_state(p_state jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_state is null or jsonb_typeof(p_state) <> 'object' then
    raise exception 'state must be a JSON object';
  end if;
  insert into app.config (key, value) values ('store_updates_state', p_state::text)
  on conflict (key) do update set value = excluded.value;
end;
$$;

-- Saves the webhook and App Store Connect key. A null leaves that one as it is. Answers which
-- of them are now set (names only, never values).
create function public.save_store_updates_secrets(
  p_webhook text,
  p_asc_key_id text,
  p_asc_issuer_id text,
  p_asc_private_key text
)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pair record;
begin
  for v_pair in
    select * from (values
      ('store_updates_discord_webhook', p_webhook),
      ('store_updates_asc_key_id', p_asc_key_id),
      ('store_updates_asc_issuer_id', p_asc_issuer_id),
      ('store_updates_asc_private_key', p_asc_private_key)
    ) as t(key, value)
  loop
    if nullif(btrim(v_pair.value), '') is not null then
      insert into app.config (key, value) values (v_pair.key, btrim(v_pair.value))
      on conflict (key) do update set value = excluded.value;
    end if;
  end loop;
  return array(
    select c.key from app.config c
    where c.key in ('store_updates_discord_webhook', 'store_updates_asc_key_id',
                    'store_updates_asc_issuer_id', 'store_updates_asc_private_key')
    order by c.key
  );
end;
$$;

revoke execute on function public.store_updates_settings() from public, anon, authenticated;
revoke execute on function public.save_store_updates_state(jsonb) from public, anon, authenticated;
revoke execute on function public.save_store_updates_secrets(text, text, text, text) from public, anon, authenticated;
grant execute on function public.store_updates_settings() to service_role;
grant execute on function public.save_store_updates_state(jsonb) to service_role;
grant execute on function public.save_store_updates_secrets(text, text, text, text) to service_role;

-- Every 10 minutes. Until the webhook arrives the website just answers "not set up yet".
do $$
begin
  perform cron.schedule(
    'aurora-store-updates',
    '*/10 * * * *',
    $job$select app.call_site_job('store_updates_url', '{"source":"db"}'::jsonb, 30000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
