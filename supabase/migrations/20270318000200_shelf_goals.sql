-- Read certain books
--
-- A goal to read every book on one of your shelves, by a day if you like. The books are the
-- shelf's own, so there is one list to keep, and it can be changed from the Library too. Friends
-- see your shelves as before; the goal itself is yours alone, so it has a table of its own.

create table public.shelf_goals (
  collection_id uuid primary key references public.collections (id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  finish_by date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint shelf_goals_date check (finish_by between date '2000-01-01' and date '2100-12-31')
);
create index shelf_goals_user_idx on public.shelf_goals (user_id, created_at);

create trigger shelf_goals_touch before update on public.shelf_goals
  for each row execute function app.touch_updated_at();

alter table public.shelf_goals enable row level security;
create policy shelf_goals_select_own on public.shelf_goals for select to authenticated
  using (user_id = (select auth.uid()));
create policy shelf_goals_insert_own on public.shelf_goals for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.collections c where c.id = collection_id and c.user_id = (select auth.uid()))
  );
create policy shelf_goals_update_own on public.shelf_goals for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.collections c where c.id = collection_id and c.user_id = (select auth.uid()))
  );
create policy shelf_goals_delete_own on public.shelf_goals for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.shelf_goals from anon, authenticated;
grant select, delete on public.shelf_goals to authenticated;
grant insert (collection_id, user_id, finish_by), update (collection_id, user_id, finish_by)
  on public.shelf_goals to authenticated;
grant all on public.shelf_goals to service_role;

/**
 * Set or change a goal to read a shelf's books, all at once. Without `p_shelf` it makes a new
 * shelf called `p_name`. `p_books` (user_books ids) becomes what is on the shelf, and the books
 * that stay keep their place; null leaves the shelf's books alone. Runs as the reader, so row
 * level security keeps it to their own shelves and books.
 */
create function public.save_shelf_goal(
  p_shelf uuid default null,
  p_name text default null,
  p_books uuid[] default null,
  p_finish_by date default null
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_shelf uuid := p_shelf;
begin
  if v_shelf is null then
    if coalesce(cardinality(p_books), 0) = 0 then
      raise exception 'Pick at least one book.';
    end if;
    insert into public.collections (name) values (btrim(p_name)) returning id into v_shelf;
  elsif p_books is not null then
    if cardinality(p_books) = 0 then
      raise exception 'Pick at least one book.';
    end if;
    delete from public.collection_books
      where collection_id = v_shelf and user_book_id <> all (p_books);
  end if;
  if p_books is not null then
    insert into public.collection_books (collection_id, user_book_id)
      select v_shelf, b from (select distinct unnest(p_books) as b) picked
      on conflict do nothing;
  end if;
  insert into public.shelf_goals (collection_id, finish_by) values (v_shelf, p_finish_by)
    on conflict (collection_id) do update set finish_by = excluded.finish_by;
  return v_shelf;
end;
$$;

revoke execute on function public.save_shelf_goal(uuid, text, uuid[], date) from public, anon;
grant execute on function public.save_shelf_goal(uuid, text, uuid[], date) to authenticated, service_role;
