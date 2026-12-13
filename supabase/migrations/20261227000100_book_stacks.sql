-- Stacks: a few books of one Library section grouped into one tile, like iPhone folders
-- (drag a cover onto another and hold, or select books and tap Stack; web + iPhone).
-- A book is in at most one stack (user_books.stack_id). A stack holds books of one section:
-- a book that changes section (status, or the year it was read) leaves its stack, and a
-- stack left with fewer than two books is taken apart. Owner only; friends just see books.

create table public.book_stacks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  name text not null,
  created_at timestamptz not null default now(),
  constraint book_stacks_name check (char_length(btrim(name)) between 1 and 60)
);

create index book_stacks_user on public.book_stacks (user_id);

alter table public.user_books add column stack_id uuid references public.book_stacks (id) on delete set null;
create index user_books_stack on public.user_books (stack_id) where stack_id is not null;

alter table public.book_stacks enable row level security;
create policy book_stacks_select_own on public.book_stacks for select to authenticated
  using (user_id = auth.uid());
create policy book_stacks_insert_own on public.book_stacks for insert to authenticated
  with check (user_id = auth.uid());
create policy book_stacks_update_own on public.book_stacks for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy book_stacks_delete_own on public.book_stacks for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, update, delete on public.book_stacks to authenticated;
grant all on public.book_stacks to service_role;

-- Same trigger as the Library order (it fires after user_books_touch): leaving the section
-- also leaves the stack; a stack must be the reader's own; and stacking, like rearranging,
-- is not an update to the book.
create or replace function app.user_books_library_order()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status is distinct from old.status
     or (new.status = 'finished' and extract(year from new.finished_on) is distinct from extract(year from old.finished_on)) then
    new.library_position := 0;
    if new.stack_id is not distinct from old.stack_id then
      new.stack_id := null;
    end if;
  end if;
  if new.stack_id is distinct from old.stack_id and new.stack_id is not null
     and not exists (select 1 from public.book_stacks s where s.id = new.stack_id and s.user_id = new.user_id) then
    raise exception 'not your stack' using errcode = '42501';
  end if;
  if (to_jsonb(new) - 'library_position' - 'stack_id' - 'updated_at') = (to_jsonb(old) - 'library_position' - 'stack_id' - 'updated_at') then
    new.updated_at := old.updated_at;
  end if;
  return new;
end;
$$;

-- A stack with one book left is no stack: free the book and drop it (and empty ones). On
-- every update, not "of stack_id": the trigger above can clear it when the status changes.
create function app.user_books_stack_cleanup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.stack_id is not null and (tg_op = 'DELETE' or new.stack_id is distinct from old.stack_id) then
    if (select count(*) from public.user_books ub where ub.stack_id = old.stack_id) < 2 then
      update public.user_books set stack_id = null where stack_id = old.stack_id;
      delete from public.book_stacks where id = old.stack_id;
    end if;
  end if;
  return null;
end;
$$;

create trigger user_books_stack_cleanup after update or delete on public.user_books
  for each row execute function app.user_books_stack_cleanup();

-- Stack books together: into an existing stack (p_stack), or a new one named p_name.
-- Returns the stack. Only the reader's own books move (RLS on user_books, plus user_id).
create function public.stack_books(p_entries uuid[], p_name text default null, p_stack uuid default null)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_stack uuid := p_stack;
begin
  if v_stack is null then
    insert into public.book_stacks (name) values (coalesce(nullif(btrim(p_name), ''), 'Stack'))
    returning id into v_stack;
  elsif not exists (select 1 from public.book_stacks s where s.id = v_stack and s.user_id = (select auth.uid())) then
    raise exception 'not your stack' using errcode = '42501';
  end if;
  update public.user_books
  set stack_id = v_stack
  where id = any(p_entries) and user_id = (select auth.uid());
  return v_stack;
end;
$$;

revoke execute on function public.stack_books(uuid[], text, uuid) from public, anon;
grant execute on function public.stack_books(uuid[], text, uuid) to authenticated;
