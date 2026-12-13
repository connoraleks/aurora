-- Your own order of the books within each Library section (Reading now, Read in 2026, ...),
-- set by dragging (web + iPhone). Home's "Continue reading" shows the first Reading book.
-- 0 = not placed: those come first, newest first, so a new book shows up on top until moved.

alter table public.user_books add column library_position integer not null default 0;

-- Rearranging is not an update to the book: keep updated_at (Recently updated, activity), and
-- a book that changes section (status, or the year it was read) starts unplaced there. Named
-- to run after user_books_touch (triggers fire in name order).
create function app.user_books_library_order()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status is distinct from old.status
     or (new.status = 'finished' and extract(year from new.finished_on) is distinct from extract(year from old.finished_on)) then
    new.library_position := 0;
  end if;
  if (to_jsonb(new) - 'library_position' - 'updated_at') = (to_jsonb(old) - 'library_position' - 'updated_at') then
    new.updated_at := old.updated_at;
  end if;
  return new;
end;
$$;

create trigger user_books_touch_library_order before update on public.user_books
  for each row execute function app.user_books_library_order();

-- Security invoker: RLS (owner-only update) decides what changes; the user_id check keeps a
-- stray id from someone else's shelf out even so.
create function public.reorder_library(p_entries uuid[])
returns void
language sql
security invoker
set search_path = ''
as $$
  update public.user_books ub
  set library_position = o.ord
  from unnest(p_entries) with ordinality as o(id, ord)
  where ub.id = o.id and ub.user_id = (select auth.uid());
$$;

revoke execute on function public.reorder_library(uuid[]) from public, anon;
grant execute on function public.reorder_library(uuid[]) to authenticated;
