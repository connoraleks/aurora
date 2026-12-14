-- "Arrange by Status" (now how a Library starts) shows everything you've read as ONE shelf, in
-- the order you read it until you move a book. library_position can't hold that order: it is
-- a book's place within one section of "Year read" (1, 2, 3… inside each year), so the years
-- would interleave, and app versions already installed keep saving it per year.
-- user_books.read_position is the book's place on the whole Read shelf (0 = not placed: those
-- come first, most recently finished first, so a book you just finished lands on top).

alter table public.user_books add column read_position integer not null default 0;

-- As before (20270114000100_stacks_span_years.sql), plus: a book that stops being Read (or
-- becomes Read) starts unplaced on the Read shelf, and moving it there is not an update to
-- the book.
create or replace function app.user_books_library_order()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status is distinct from old.status
     or (new.status = 'finished' and extract(year from new.finished_on) is distinct from extract(year from old.finished_on)) then
    new.library_position := 0;
  end if;
  if new.status is distinct from old.status then
    new.read_position := 0;
  end if;
  -- Only a change of status takes a book out of its stack (unless this update moves it).
  if new.status is distinct from old.status and new.stack_id is not distinct from old.stack_id then
    new.stack_id := null;
  end if;
  if new.stack_id is distinct from old.stack_id then
    -- A book starts unplaced in a stack it joins, and keeps no place from one it left.
    if new.stack_position is not distinct from old.stack_position then
      new.stack_position := 0;
    end if;
    if new.stack_id is not null
       and not exists (select 1 from public.book_stacks s where s.id = new.stack_id and s.user_id = new.user_id) then
      raise exception 'not your stack' using errcode = '42501';
    end if;
  end if;
  if new.stack_id is null then
    new.stack_position := 0;
  end if;
  -- Rearranging and stacking are not updates to the book.
  if (to_jsonb(new) - 'library_position' - 'read_position' - 'stack_id' - 'stack_position' - 'last_active_at' - 'updated_at')
     = (to_jsonb(old) - 'library_position' - 'read_position' - 'stack_id' - 'stack_position' - 'last_active_at' - 'updated_at') then
    new.updated_at := old.updated_at;
  end if;
  return new;
end;
$$;

-- Your own order of the Read shelf: your Read books, in order. Security invoker: RLS
-- (owner-only update) decides what changes; the user_id check keeps a stray id from someone
-- else's shelf out even so, and books that aren't Read are skipped.
create function public.reorder_read_shelf(p_entries uuid[])
returns void
language sql
security invoker
set search_path = ''
as $$
  update public.user_books ub
  set read_position = o.ord
  from unnest(p_entries) with ordinality as o(id, ord)
  where ub.id = o.id and ub.user_id = (select auth.uid()) and ub.status = 'finished';
$$;

revoke execute on function public.reorder_read_shelf(uuid[]) from public, anon;
grant execute on function public.reorder_read_shelf(uuid[]) to authenticated;
