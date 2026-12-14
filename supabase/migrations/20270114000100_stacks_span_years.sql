-- Stacks can hold books read in different years: a series read over several years stays one
-- stack. A stack still holds books of one status, so a book that changes status leaves its
-- stack; a book whose finish year changes keeps it (it only gives up its place in the year's
-- own order, as before). The Library shows the stack once, in the year of its latest finish.
--
-- Because a stack can now reach across Library sections, its own order can't borrow
-- library_position (a place within one section) any more: user_books.stack_position is the
-- book's place inside its stack (0 = not placed: the apps fall back to series order, else
-- the order the books were read in). Mirrors domain/bookcase.ts stackOrder and
-- ios/Aurora/Shelf/Bookcase.swift.

alter table public.user_books add column stack_position integer not null default 0;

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
  if (to_jsonb(new) - 'library_position' - 'stack_id' - 'stack_position' - 'last_active_at' - 'updated_at')
     = (to_jsonb(old) - 'library_position' - 'stack_id' - 'stack_position' - 'last_active_at' - 'updated_at') then
    new.updated_at := old.updated_at;
  end if;
  return new;
end;
$$;

-- Your own order inside one stack: the books of p_stack, in order. Books that aren't yours or
-- aren't in that stack are left alone.
create function public.reorder_stack(p_stack uuid, p_entries uuid[])
returns void
language sql
security invoker
set search_path = ''
as $$
  update public.user_books ub
  set stack_position = o.ord
  from unnest(p_entries) with ordinality as o(id, ord)
  where ub.id = o.id and ub.user_id = (select auth.uid()) and ub.stack_id = p_stack;
$$;

revoke execute on function public.reorder_stack(uuid, uuid[]) from public, anon;
grant execute on function public.reorder_stack(uuid, uuid[]) to authenticated;
