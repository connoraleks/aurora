-- The daily TestFlight feedback copy (screenshots and crash reports with a comment, into the
-- operator inbox) ran on a GitHub Actions schedule that barely fired, and it needed Supabase
-- keys that were never added to GitHub. It now runs on the website, woken daily by pg_cron
-- like the other jobs, with the App Store Connect key the Discord posts already use.

insert into app.config (key, value)
values ('testflight_feedback_url', 'https://bookworms.live/api/v1/testflight-feedback')
on conflict (key) do nothing;

-- The App Store Connect API key, for the website's jobs. Server key only.
create function public.app_store_connect_key()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'keyId', (select value from app.config where key = 'store_updates_asc_key_id'),
    'issuerId', (select value from app.config where key = 'store_updates_asc_issuer_id'),
    'privateKey', (select value from app.config where key = 'store_updates_asc_private_key')
  );
$$;

revoke execute on function public.app_store_connect_key() from public, anon, authenticated;
grant execute on function public.app_store_connect_key() to service_role;

-- Daily at 11:00 UTC (6 AM US Eastern), as before.
do $$
begin
  perform cron.schedule(
    'aurora-testflight-feedback',
    '0 11 * * *',
    $job$select app.call_site_job('testflight_feedback_url', '{"source":"db"}'::jsonb, 60000)$job$
  );
exception when others then
  raise notice 'pg_cron not available: %', sqlerrm;
end
$$;
