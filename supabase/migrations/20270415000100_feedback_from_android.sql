-- Feedback from the Android app: its notes say "android" where the website's say "web" and
-- the iPhone app's say "ios". Nothing that's there changes.

alter table public.feedback drop constraint feedback_platform_check;
alter table public.feedback add constraint feedback_platform_check check (platform in ('web', 'ios', 'android'));
