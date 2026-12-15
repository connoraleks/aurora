-- The website's two background jobs (send waiting notifications, catch up on book genres)
-- were plain URLs anyone could call. Calling them only did work that was already due, but a
-- stranger could run them in a loop (database calls and Open Library lookups on our
-- account), and the reply says how many notifications went out.
--
-- Now the jobs want a secret. It is made here, inside the database, so it is never in the
-- repository or anyone's settings page. The database sends it when it wakes a job, and the
-- website asks the database whether the secret a caller sent is the right one.
--
-- To change the secret later (SQL editor):
--   update app.config set value = replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')
--   where key = 'job_secret';

revoke all on table app.config from public, anon, authenticated;

insert into app.config (key, value)
values
  ('job_secret', replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')),
  ('genre_catch_up_url', 'https://bookworms.live/api/v1/books/genres/catch-up')
on conflict (key) do nothing;

-- Is this the jobs' secret? Asked by the website (service role) for each job request.
-- Compares digests, so how long the answer takes says nothing about the secret.
create function public.is_job_secret(p_secret text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select sha256(convert_to(c.value, 'UTF8')) = sha256(convert_to(p_secret, 'UTF8'))
      from app.config c
      where c.key = 'job_secret' and char_length(c.value) >= 32
    ),
    false
  );
$$;

revoke execute on function public.is_job_secret(text) from public, anon, authenticated;
grant execute on function public.is_job_secret(text) to service_role;

-- Calls one of the website's jobs with the secret (pg_net sends after commit). Without
-- pg_net (tests, local Postgres) this does nothing. Never fails the caller.
create function app.call_site_job(p_url_key text, p_body jsonb, p_timeout_ms int default 10000)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text := (select value from app.config where key = p_url_key);
  v_secret text := (select value from app.config where key = 'job_secret');
begin
  if v_url is null or v_secret is null then
    return;
  end if;
  if to_regprocedure('net.http_post(text, jsonb, jsonb, jsonb, integer)') is null then
    return;
  end if;
  execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := $4)'
    using v_url,
          p_body,
          jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_secret),
          p_timeout_ms;
exception when others then
  -- Jobs are best effort; never fail the write (or the schedule) that asked for one.
  null;
end;
$$;

revoke execute on function app.call_site_job(text, jsonb, int) from public, anon, authenticated;

-- Wake the sender as soon as notifications are written, now with the secret.
create or replace function app.wake_notification_delivery()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform app.call_site_job('deliver_url', '{"source":"db"}'::jsonb);
  return null;
exception when others then
  return null;
end;
$$;

-- The daily sweep (meeting reminders, clearing out old notifications, anything a wake-up
-- missed) and the hourly genre catch-up used to be Vercel Cron's; Vercel can't send a secret
-- the database made, so pg_cron runs them from here at the same times. Plain Postgres has no
-- pg_cron; that's fine.
do $$
begin
  perform cron.schedule(
    'aurora-notification-sweep',
    '17 13 * * *',
    $job$select app.call_site_job('deliver_url', '{"source":"db","sweep":true}'::jsonb, 60000)$job$
  );
  perform cron.schedule(
    'aurora-genre-catch-up',
    '41 * * * *',
    $job$select app.call_site_job('genre_catch_up_url', '{"source":"db"}'::jsonb, 60000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
