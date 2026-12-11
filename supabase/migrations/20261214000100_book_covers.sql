-- Book covers: pick the right edition's cover, and let readers choose one.
--
-- Covers came from whichever edition Open Library had scanned first, so some books showed
-- a Spanish translation, a German paperback or a large-print reissue. The website now
-- scores a work's editions (src/domain/covers.ts) and sets the cover through
-- refresh_book_cover; readers can pick another edition's cover with set_book_cover.
-- Both accept only Open Library cover images, so nobody can put an arbitrary picture on
-- a book everyone shares.

alter table public.books
  -- 'chosen' once a reader picks a cover; automatic refreshes never override it.
  add column cover_source text not null default 'auto',
  add column cover_chosen_by uuid references public.profiles (id) on delete set null,
  -- When the automatic pick last ran. Null means "not checked yet" (every existing book).
  add column cover_checked_at timestamptz,
  add constraint books_cover_source check (cover_source in ('auto', 'chosen'));

create index books_cover_unchecked_idx on public.books (id) where cover_checked_at is null;

create function app.is_open_library_cover(p_url text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_url ~ '^https://covers\.openlibrary\.org/b/id/[0-9]{1,12}-[SML]\.jpg$';
$$;

-- The automatic pick. Only for readers of the book, never over a reader's choice. A null
-- cover just records that the book was checked (nothing safe to pick).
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

  select cover_url into v_old from public.books where id = p_book and cover_source = 'auto' for update;
  if not found then
    return false; -- a reader chose this cover; leave it
  end if;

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

-- A reader's own pick, from the editions the website lists. Any reader of the book can
-- change it (clubs are small groups of friends); the last pick wins and is remembered.
create function public.set_book_cover(p_book uuid, p_cover_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if not app.reads_book(p_book) then
    raise exception 'add the book to your shelf first' using errcode = '42501';
  end if;
  if p_cover_url is null or not app.is_open_library_cover(p_cover_url) then
    raise exception 'covers must come from Open Library' using errcode = '22023';
  end if;

  update public.books
  set cover_url = p_cover_url, cover_source = 'chosen', cover_chosen_by = auth.uid(), cover_checked_at = now()
  where id = p_book;
end;
$$;

revoke execute on function public.refresh_book_cover(uuid, text, text) from public, anon;
revoke execute on function public.set_book_cover(uuid, text) from public, anon;
grant execute on function public.refresh_book_cover(uuid, text, text) to authenticated;
grant execute on function public.set_book_cover(uuid, text) to authenticated;
