-- Daily rings: a per-reader daily target in pages (a minute of listening counts as a page).
alter table public.user_settings
  add column if not exists daily_goal_pages smallint not null default 20
    check (daily_goal_pages between 1 and 500);
