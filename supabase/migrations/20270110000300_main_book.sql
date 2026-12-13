-- Home's main book (Continue reading, the cover backdrop and the iPhone widgets) is the
-- Reading book you were last active in: opened in the iPhone reader, logged progress on
-- (by hand, in the app or from a widget), or started. Imports don't count, and neither does
-- rearranging the Library. user_books.last_active_at holds that moment; Home sorts its
-- Reading books by it, newest first (src/domain/bookcase.ts byRecentActivity, mirrored in
-- ios/Aurora/Shelf/Bookcase.swift).

alter table public.user_books add column last_active_at timestamptz;

-- Until now: the last progress you logged yourself; a book you put on your shelf yourself
-- with no logs counts from when you added it. Imported books with no logs of yours stay empty.
update public.user_books ub
set last_active_at = coalesce(
  (
    select max(coalesce(e.recorded_at, e.created_at))
    from public.progress_events e
    where e.user_book_id = ub.id and e.source not in ('goodreads', 'storygraph', 'hardcover')
  ),
  case when ub.import_id is null and ub.source in ('manual', 'in_app') then ub.created_at end
);

-- Home's query: your Reading books, most recently active first.
create index user_books_active_idx on public.user_books (user_id, last_active_at desc nulls last);

-- A log of your own (not an import) makes the book the one you were last in. Same function
-- as before otherwise.
create or replace function app.progress_events_apply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.user_books ub
  set progress_percent = new.percent,
      format = coalesce(ub.format, new.format),
      status = case
        when new.percent >= 100 then 'finished'::public.shelf_status
        when ub.status in ('want_to_read', 'finished', 'did_not_finish') then 'reading'::public.shelf_status
        else ub.status
      end,
      started_on = coalesce(ub.started_on, (new.created_at at time zone 'utc')::date),
      finished_on = case
        when new.percent >= 100 then coalesce(ub.finished_on, (new.created_at at time zone 'utc')::date)
        else null
      end,
      last_active_at = case
        when new.source in ('goodreads', 'storygraph', 'hardcover') then ub.last_active_at
        else greatest(ub.last_active_at, coalesce(new.recorded_at, now()))
      end
  where ub.id = new.user_book_id;
  return new;
end;
$$;

-- Starting a book counts too: adding it as Reading (not by an import), or moving it to Reading.
create function app.user_books_started_active()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'reading' and (
    (tg_op = 'INSERT' and new.import_id is null and new.last_active_at is null)
    or (tg_op = 'UPDATE' and old.status is distinct from 'reading')
  ) then
    new.last_active_at := now();
  end if;
  return new;
end;
$$;

create trigger user_books_started_active before insert or update of status on public.user_books
  for each row execute function app.user_books_started_active();

-- Same as before (book_stacks migration), and being active in a book is not an update to it
-- either: opening it in the reader keeps updated_at (Recently updated, friends' views).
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
  if (to_jsonb(new) - 'library_position' - 'stack_id' - 'last_active_at' - 'updated_at')
     = (to_jsonb(old) - 'library_position' - 'stack_id' - 'last_active_at' - 'updated_at') then
    new.updated_at := old.updated_at;
  end if;
  return new;
end;
$$;

-- Opening a book in the iPhone reader (its "reading now" heartbeat) makes it the one you were
-- last in. Only while "Show when I'm reading" is on: friends who can see your shelf could
-- otherwise tell when you open a book even though you hid that. With it off, the reader's
-- progress syncs (every percent or couple of minutes) still count.
create or replace function public.set_reading_now(p_book uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_book is null or not app.shows_reading_now(auth.uid()) then
    delete from public.reading_presence where user_id = auth.uid();
    return;
  end if;
  insert into public.reading_presence (user_id, book_id)
  values (auth.uid(), p_book)
  on conflict (user_id) do update
    set book_id = excluded.book_id,
        -- A new book (or a gap of 10+ minutes) starts a new sitting.
        started_at = case
          when public.reading_presence.book_id <> excluded.book_id
            or public.reading_presence.updated_at < now() - interval '10 minutes'
          then now()
          else public.reading_presence.started_at
        end,
        updated_at = now();
  -- The heartbeat comes every couple of minutes; a minute's precision is plenty.
  update public.user_books
  set last_active_at = now()
  where user_id = auth.uid() and book_id = p_book
    and (last_active_at is null or last_active_at < now() - interval '1 minute');
end;
$$;
