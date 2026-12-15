-- Security scan 2026-12-15 (findings F5, F13, F15, F17): readers could change shared
-- catalog rows that every other reader sees.
--
-- 1. refresh_book_cover is for the server only. The website still runs the cover check
--    for a reader's own shelf, but writes the pick with its own key (saveToCatalog), so a
--    reader can no longer call it with a cover, title or Open Library id of their choosing.
-- 2. Readers can't insert into books directly any more. Every app path already goes
--    through upsert_book, upsert_comic or the import functions, which can't pre-set the
--    "checked" flags that stop the automatic cover, title and description lookups.
-- 3. A shared cover must come from a catalog we use (Open Library, Google Books,
--    Hardcover, Metron). Anything else is dropped (the book shows no cover until its
--    check picks one), so a viewer's browser never loads an image from a host a reader
--    chose. Malformed catalog ids are dropped the same way.
-- 4. upsert_comic only fills comic fields on a row it found by its Metron id or that is
--    already a comic, so a reader can't turn an ordinary book into a comic by its ISBN.

-- 1 ---------------------------------------------------------------------------------------

create or replace function public.refresh_book_cover(
  p_book uuid,
  p_cover_url text default null,
  p_open_library_id text default null,
  p_title text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old text;
  v_checked timestamptz;
begin
  if p_cover_url is not null and not app.is_open_library_cover(p_cover_url) then
    raise exception 'covers must come from Open Library' using errcode = '22023';
  end if;
  if p_open_library_id is not null and p_open_library_id !~ '^OL[0-9]{1,12}W$' then
    raise exception 'bad Open Library id' using errcode = '22023';
  end if;
  if p_title is not null and char_length(trim(p_title)) not between 1 and 500 then
    raise exception 'bad title' using errcode = '22023';
  end if;

  select cover_url, cover_checked_at into v_old, v_checked from public.books where id = p_book for update;

  update public.books b
  set cover_url = coalesce(p_cover_url, b.cover_url),
      title = case when v_checked is null and p_title is not null then trim(p_title) else b.title end,
      cover_checked_at = now(),
      open_library_id = coalesce(
        b.open_library_id,
        case when not exists (select 1 from public.books x where x.open_library_id = p_open_library_id) then p_open_library_id end
      )
  where b.id = p_book;
  return p_cover_url is not null and p_cover_url is distinct from v_old;
end;
$$;

revoke execute on function public.refresh_book_cover(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.refresh_book_cover(uuid, text, text, text) to service_role;

-- 2 ---------------------------------------------------------------------------------------

drop policy if exists books_insert on public.books;
revoke insert on public.books from authenticated;

-- 3 ---------------------------------------------------------------------------------------

create function app.is_catalog_cover(p_url text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select char_length(p_url) <= 1000
     and p_url ~ '^https://(covers\.openlibrary\.org|books\.google\.com|[a-z0-9-]+\.googleusercontent\.com|assets\.hardcover\.app|static\.metron\.cloud)/';
$$;

create function app.books_clean_catalog_fields()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.cover_url is not null and not app.is_catalog_cover(new.cover_url) then
    new.cover_url := null;
  end if;
  if new.isbn13 is not null and new.isbn13 !~ '^[0-9]{13}$' then
    new.isbn13 := null;
  end if;
  if new.open_library_id is not null and new.open_library_id !~ '^OL[0-9]{1,12}[WM]$' then
    new.open_library_id := null;
  end if;
  if new.google_books_id is not null and new.google_books_id !~ '^[A-Za-z0-9_-]{4,40}$' then
    new.google_books_id := null;
  end if;
  return new;
end;
$$;

create trigger books_clean_catalog_fields
  before insert or update of cover_url, isbn13, open_library_id, google_books_id on public.books
  for each row execute function app.books_clean_catalog_fields();

-- 4 ---------------------------------------------------------------------------------------

create or replace function public.upsert_comic(
  p_title text,
  p_kind public.comic_kind,
  p_metron_id text default null,
  p_metron_series_id text default null,
  p_series_name text default null,
  p_issue_number text default null,
  p_series_position numeric default null,
  p_series_count int default null,
  p_authors text[] default '{}',
  p_cover_url text default null,
  p_published_year int default null,
  p_page_count int default null,
  p_isbn13 text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_comic boolean;
  v_number text := nullif(trim(p_issue_number), '');
  v_series text := nullif(trim(p_series_name), '');
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_title is null or char_length(trim(p_title)) = 0 then
    raise exception 'title is required' using errcode = '22023';
  end if;

  select id, (comic_kind is not null or (p_metron_id is not null and metron_id = p_metron_id))
  into v_id, v_comic
  from public.books
  where (p_metron_id is not null and metron_id = p_metron_id)
     or (p_isbn13 is not null and isbn13 = p_isbn13)
  order by (metron_id = p_metron_id) desc nulls last, created_at
  limit 1;

  if v_id is null then
    begin
      insert into public.books (
        title, authors, cover_url, published_year, page_count, isbn13, comic_kind, issue_number,
        metron_id, metron_series_id, series_name, series_position, series_count, created_by
      )
      values (
        trim(p_title), coalesce(p_authors, '{}'), p_cover_url, p_published_year, p_page_count, p_isbn13, p_kind,
        v_number, p_metron_id, p_metron_series_id, v_series, p_series_position, p_series_count, auth.uid()
      )
      returning id into v_id;
      return v_id;
    exception when unique_violation then
      select id into v_id
      from public.books
      where (p_metron_id is not null and metron_id = p_metron_id)
         or (p_isbn13 is not null and isbn13 = p_isbn13)
      limit 1;
      return v_id;
    end;
  end if;

  -- Found only by ISBN and not a comic: it's someone's ordinary book. Hand it back as it is.
  if not v_comic then
    return v_id;
  end if;

  begin
    update public.books b
    set cover_url = coalesce(b.cover_url, p_cover_url),
        published_year = coalesce(b.published_year, p_published_year),
        page_count = coalesce(b.page_count, p_page_count),
        comic_kind = coalesce(b.comic_kind, p_kind),
        issue_number = coalesce(b.issue_number, v_number),
        series_name = coalesce(b.series_name, v_series),
        series_position = coalesce(b.series_position, p_series_position),
        series_count = coalesce(b.series_count, p_series_count),
        metron_series_id = coalesce(b.metron_series_id, p_metron_series_id),
        metron_id = coalesce(b.metron_id, case when not exists (select 1 from public.books x where x.metron_id = p_metron_id) then p_metron_id end),
        isbn13 = coalesce(b.isbn13, case when not exists (select 1 from public.books x where x.isbn13 = p_isbn13) then p_isbn13 end)
    where b.id = v_id;
  exception when unique_violation then
    null;
  end;
  return v_id;
end;
$$;
