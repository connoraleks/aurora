-- Books a club read together, in the app or not.
--
-- Most clubs are older than their place in Book Worms, so their shelf stood empty, or was filled
-- with books members happen to have in common. Now it holds what the club read, and the owner and
-- admins can add what it read before or somewhere else.
--
-- 1. When the club read a book: a year, or a month and a year, since nobody remembers the day.
--    The database writes it down when a club finishes a book in the app (on the website, or on
--    any version of the apps); an admin can change it. Null for a book nobody remembers the
--    year of.
-- 2. The club's favorite: one of its finished books.
-- 3. Adding past books tells nobody: they're no news.

alter table public.club_books
  add column read_year smallint,
  add column read_month smallint,
  add column is_favorite boolean not null default false,
  add constraint club_books_read_year check (read_year between 1900 and 2200),
  add constraint club_books_read_month check (read_month is null or (read_year is not null and read_month between 1 and 12)),
  add constraint club_books_favorite_finished check (not is_favorite or status = 'finished');

comment on column public.club_books.read_year is 'The year the club finished the book. Null until then, or when nobody remembers.';
comment on column public.club_books.read_month is 'The month the club finished the book, 1 to 12. Null when only the year is known.';
comment on column public.club_books.is_favorite is 'The club''s favorite of the books it read: one at most.';

create unique index club_books_one_favorite on public.club_books (club_id) where is_favorite;

-- Books finished until now: the club moved on to its next book when it was done with this one.
update public.club_books cb
set read_year = extract(year from d.done)::smallint, read_month = extract(month from d.done)::smallint
from (
  select f.id,
    coalesce(
      (select min(n.started_at) from public.club_books n where n.club_id = f.club_id and n.id <> f.id and n.started_at > coalesce(f.started_at, f.created_at)),
      f.started_at, f.created_at
    ) at time zone 'UTC' as done
  from public.club_books f
  where f.status = 'finished'
) d
where d.id = cb.id;

create function app.club_books_read_when()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if new.status <> 'finished' then
    -- Read again: it's finished again when the club says so.
    new.read_year := null;
    new.read_month := null;
    new.is_favorite := false;
  elsif tg_op = 'UPDATE' and old.status = 'current' and new.read_year is not distinct from old.read_year then
    new.read_year := extract(year from now() at time zone 'UTC');
    new.read_month := extract(month from now() at time zone 'UTC');
  end if;
  -- Not a day that hasn't come anywhere on earth.
  if make_date(new.read_year, coalesce(new.read_month, 1), 1) > (now() at time zone 'UTC' + interval '14 hours')::date then
    raise exception 'a club can''t have read a book in the future' using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke execute on function app.club_books_read_when() from public, anon, authenticated;

create trigger club_books_read_when before insert or update of status, read_year, read_month on public.club_books
  for each row execute function app.club_books_read_when();

-- A book that arrives finished is one the club read long ago.
drop trigger club_books_notify on public.club_books;
create trigger club_books_notify after insert on public.club_books
  for each row when (new.status <> 'finished') execute function app.notify_club_books();
drop trigger club_books_chat on public.club_books;
create trigger club_books_chat after insert on public.club_books
  for each row when (new.status <> 'finished') execute function app.chat_club_events();

-- Puts books on the club's shelf of books it read: [{ "book_id", "year"?, "month"? }]. One the club
-- has in any edition stays as it is, except one waiting in Up next, which moves over. Answers how
-- many it added.
create function public.add_past_club_books(p_club uuid, p_books jsonb)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row record;
  v_had record;
  v_added int := 0;
begin
  if auth.uid() is null or not app.is_club_admin(p_club) then
    raise exception 'only club admins can add past books' using errcode = '42501';
  end if;
  if jsonb_typeof(p_books) is distinct from 'array' or jsonb_array_length(p_books) > 100 then
    raise exception 'between 1 and 100 books at a time' using errcode = '22023';
  end if;
  -- One at a time, so two admins adding the same book don't put it there twice.
  perform 1 from public.clubs where id = p_club for update;
  for v_row in
    select b.id, app.book_key(b.id) as k, r.year, r.month
    from jsonb_to_recordset(p_books) as r(book_id uuid, year smallint, month smallint)
    join public.books b on b.id = r.book_id
  loop
    select cb.id, cb.status into v_had
    from public.club_books cb
    where cb.club_id = p_club and (cb.book_id = v_row.id or app.book_key(cb.book_id) = v_row.k)
    order by (cb.status = 'upcoming')
    limit 1;
    if not found then
      insert into public.club_books (club_id, book_id, status, added_by, read_year, read_month)
      values (p_club, v_row.id, 'finished', auth.uid(), v_row.year, v_row.month);
      v_added := v_added + 1;
    elsif v_had.status = 'upcoming' then
      update public.club_books set status = 'finished', finish_by = null, read_year = v_row.year, read_month = v_row.month where id = v_had.id;
      v_added := v_added + 1;
    end if;
  end loop;
  return v_added;
end;
$$;
revoke execute on function public.add_past_club_books(uuid, jsonb) from public, anon;
grant execute on function public.add_past_club_books(uuid, jsonb) to authenticated;

-- Makes a finished book the club's favorite in place of the one before it, or takes that back.
create function public.set_club_favorite(p_club_book uuid, p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_club uuid;
begin
  select club_id into v_club from public.club_books where id = p_club_book and status = 'finished';
  if v_club is null or not app.is_club_admin(v_club) then
    raise exception 'only club admins can pick the favorite' using errcode = '42501';
  end if;
  perform 1 from public.clubs where id = v_club for update;
  update public.club_books set is_favorite = false where club_id = v_club and is_favorite and (id <> p_club_book or not p_on);
  if p_on then
    update public.club_books set is_favorite = true where id = p_club_book;
  end if;
end;
$$;
revoke execute on function public.set_club_favorite(uuid, boolean) from public, anon;
grant execute on function public.set_club_favorite(uuid, boolean) to authenticated;
