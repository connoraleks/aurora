-- Read a little more
--
-- A goal to raise how much you read on an average day, from what you read now to a bit above
-- it, by a day you pick. One at a time. Like the other goals it is the reader's alone. The
-- amounts are pages a day (listening counts as the pages heard) or minutes a day; how it is
-- going is never stored, the site works it out from the reading days (src/domain/pace-goal.ts).

create table public.pace_goals (
  user_id uuid primary key default auth.uid() references public.profiles (id) on delete cascade,
  unit text not null default 'pages',
  -- What they read on an average day when they set it.
  from_amount int not null,
  target int not null,
  ends_on date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pace_goals_unit check (unit in ('pages', 'minutes')),
  constraint pace_goals_target check (
    from_amount >= 0 and target > from_amount and target <= case unit when 'pages' then 500 else 1440 end
  ),
  constraint pace_goals_date check (ends_on between date '2000-01-01' and date '2100-12-31')
);

create trigger pace_goals_touch before update on public.pace_goals
  for each row execute function app.touch_updated_at();

alter table public.pace_goals enable row level security;
create policy pace_goals_select_own on public.pace_goals for select to authenticated
  using (user_id = (select auth.uid()));
create policy pace_goals_insert_own on public.pace_goals for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy pace_goals_update_own on public.pace_goals for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy pace_goals_delete_own on public.pace_goals for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.pace_goals from anon, authenticated;
grant select, insert, update, delete on public.pace_goals to authenticated;
grant all on public.pace_goals to service_role;
