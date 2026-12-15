-- One switch for anonymous usage stats, saved on the account.
--
-- Until now "Share anonymous usage stats" lived on each device (a cookie on the website, a
-- preference in the iPhone app), so switching it off on the phone left the website counting.
-- The switch now lives in user_settings like every other account setting; each device keeps
-- its copy only as a cache so nothing waits on the database to decide whether to count.

alter table public.user_settings
  add column share_usage_stats boolean not null default true;

comment on column public.user_settings.share_usage_stats is
  'Settings > Help improve Book Worms. False = no usage stats from any of this reader''s devices.';
