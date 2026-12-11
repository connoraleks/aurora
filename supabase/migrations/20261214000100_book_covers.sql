-- Book covers: pick the right edition's cover, and let readers choose their own.
--
-- Covers came from whichever edition Open Library had scanned first, so some books showed
-- a Spanish translation, a German paperback or a large-print reissue. The website now
-- scores a work's editions (src/domain/covers.ts) and fixes the shared cover through
-- refresh_book_cover. On top of that, each reader can choose cover art for their own copy
-- (set_my_book_cover): it shows on their shelf, bookcase and book page, while clubs keep
-- the shared cover. Both accept only Open Library cover images.

alter table public.books
  -- When the automatic pick last ran. Null means "not checked yet" (every existing book).
  add column cover_checked_at timestamptz;

alter table public.user_books
  -- The reader's own cover art for this book, or null for the book's cover.
  add column cover_url text,
  add constraint user_books_cover_url check (
    cover_url is null or cover_url ~ '^https://covers\.openlibrary\.org/b/id/[0-9]{1,12}-[SML]\.jpg$'
  );

create index books_cover_unchecked_idx on public.books (id) where cover_checked_at is null;

create function app.is_open_library_cover(p_url text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_url ~ '^https://covers\.openlibrary\.org/b/id/[0-9]{1,12}-[SML]\.jpg$';
$$;

-- The automatic pick for the shared cover. Only for readers of the book. A null cover just
-- records that the book was checked (nothing safe to pick).
create function public.refresh_book_cover(
  p_book uuid,
  p_cover_url text default null,
  p_open_library_id text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old text;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if not app.reads_book(p_book) then
    raise exception 'add the book to your shelf first' using errcode = '42501';
  end if;
  if p_cover_url is not null and not app.is_open_library_cover(p_cover_url) then
    raise exception 'covers must come from Open Library' using errcode = '22023';
  end if;
  if p_open_library_id is not null and p_open_library_id !~ '^OL[0-9]{1,12}W$' then
    raise exception 'bad Open Library id' using errcode = '22023';
  end if;

  select cover_url into v_old from public.books where id = p_book for update;

  update public.books b
  set cover_url = coalesce(p_cover_url, b.cover_url),
      cover_checked_at = now(),
      open_library_id = coalesce(
        b.open_library_id,
        case when not exists (select 1 from public.books x where x.open_library_id = p_open_library_id) then p_open_library_id end
      )
  where b.id = p_book;
  return p_cover_url is not null and p_cover_url is distinct from v_old;
end;
$$;

-- A reader's own cover art for their copy (null goes back to the book's cover). Only on
-- their own shelf entry, so it never changes what anyone else sees for the book.
create function public.set_my_book_cover(p_book uuid, p_cover_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_cover_url is not null and not app.is_open_library_cover(p_cover_url) then
    raise exception 'covers must come from Open Library' using errcode = '22023';
  end if;

  update public.user_books
  set cover_url = p_cover_url
  where user_id = auth.uid() and book_id = p_book;
  if not found then
    raise exception 'add the book to your shelf first' using errcode = '42501';
  end if;
end;
$$;

revoke execute on function public.refresh_book_cover(uuid, text, text) from public, anon;
revoke execute on function public.set_my_book_cover(uuid, text) from public, anon;
grant execute on function public.refresh_book_cover(uuid, text, text) to authenticated;
grant execute on function public.set_my_book_cover(uuid, text) to authenticated;
