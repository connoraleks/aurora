-- Dragging a book to the front of Reading now in your Library makes it Home's main book, like
-- opening or logging it does (20270110000300_main_book.sql): the book that ends up first is
-- stamped active now, if it wasn't already first. Books inside a stack don't count (their
-- order is within the stack). Mirrored on the iPhone by ShelfModel.setLibraryOrder.
create or replace function public.reorder_library(p_entries uuid[])
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_was_first uuid;
begin
  -- First before the move, as the Library showed it: placed books by place, unplaced ones
  -- (0) ahead of them, newest update first.
  select ub.id into v_was_first
  from public.user_books ub
  where ub.id = any (p_entries) and ub.user_id = (select auth.uid())
  order by ub.library_position, ub.updated_at desc
  limit 1;

  -- Security invoker: RLS (owner-only update) decides what changes; the user_id check keeps a
  -- stray id from someone else's shelf out even so.
  update public.user_books ub
  set library_position = o.ord
  from unnest(p_entries) with ordinality as o(id, ord)
  where ub.id = o.id and ub.user_id = (select auth.uid());

  if p_entries[1] is distinct from v_was_first then
    update public.user_books ub
    set last_active_at = now()
    where ub.id = p_entries[1] and ub.user_id = (select auth.uid())
      and ub.status = 'reading' and ub.stack_id is null;
  end if;
end;
$$;
