-- When a club started its current book, for "Reading since December 19 · 8 days" on the club
-- page and its Books page.
--
-- The database stamps it, because a book becomes the current one in several places: picked on
-- the website or the iPhone app (old versions too), started from Up next, or the winner of a
-- vote. It is a moment, not a day, so every member sees the day it was where they are. The
-- older start_on day was never filled in by the app.

alter table public.club_books add column started_at timestamptz;

comment on column public.club_books.started_at is
  'When the club last made this its current book (stamped by app.club_books_started). Null for a book it has not started.';

create function app.club_books_started()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.started_at := coalesce(new.started_at, now());
  elsif old.status is distinct from new.status then
    -- A book read again counts from the new start.
    new.started_at := now();
  end if;
  return new;
end;
$$;
revoke execute on function app.club_books_started() from public, anon, authenticated;

create trigger club_books_started before insert or update of status on public.club_books
  for each row when (new.status = 'current')
  execute function app.club_books_started();

-- Books being read now. A book's row is made when it is picked, which is also when the club
-- started it unless it waited in Up next first.
update public.club_books
set started_at = coalesce(start_on::timestamp at time zone 'UTC' + interval '12 hours', created_at)
where status = 'current';
