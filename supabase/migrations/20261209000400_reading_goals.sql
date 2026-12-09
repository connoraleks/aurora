-- Yearly reading goals ("24 books in 2027").
--
-- One row per reader per year. Progress toward the goal isn't stored: it's the count of
-- books finished that year on the reader's shelf, so it can't drift. Visible to the same
-- people who can see the reader's shelf (themselves, friends, clubmates).

create table public.reading_goals (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  year int not null,
  books int not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, year),
  constraint reading_goals_year check (year between 2000 and 2100),
  constraint reading_goals_books check (books between 1 and 1000)
);

create trigger reading_goals_touch before update on public.reading_goals
  for each row execute function app.touch_updated_at();

alter table public.reading_goals enable row level security;

create policy reading_goals_select on public.reading_goals for select to authenticated
  using (app.can_see_reader(user_id));
create policy reading_goals_insert_own on public.reading_goals for insert to authenticated
  with check (user_id = auth.uid());
create policy reading_goals_update_own on public.reading_goals for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy reading_goals_delete_own on public.reading_goals for delete to authenticated
  using (user_id = auth.uid());

-- Supabase no longer grants table access to the API roles automatically.
grant select, insert, update, delete on public.reading_goals to authenticated;
grant all on public.reading_goals to service_role;
