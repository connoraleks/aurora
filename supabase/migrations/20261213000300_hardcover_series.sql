-- Hardcover import and series.
--
-- Readers bring their history from Hardcover (and through it Goodreads and StoryGraph) by
-- pasting a Hardcover API key once. The website fetches their library server-side, never
-- stores the key, and adds each book through import_hardcover_book below. Series details
-- from Hardcover are kept on the book, so every reader sees "Book 3 of 9".

alter table public.books
  add column series_name text,
  add column series_slug text,
  add column series_position numeric(6, 2),
  add column series_count int,
  add column hardcover_series_id text,
  add constraint books_series_name_length check (series_name is null or char_length(series_name) between 1 and 300),
  add constraint books_series_slug_format check (series_slug is null or series_slug ~ '^[a-z0-9-]{1,200}$'),
  add constraint books_series_position check (series_position is null or series_position >= 0),
  add constraint books_series_count check (series_count is null or series_count between 1 and 10000);

create index books_hardcover_series_idx on public.books (hardcover_series_id) where hardcover_series_id is not null;

-- Add or match a book from Hardcover and fill in what the catalog is missing (never
-- overwriting), then shelve it for the caller unless it's already on their shelf.
create function public.import_hardcover_book(
  p_hardcover_id text,
  p_title text,
  p_authors text[] default '{}',
  p_cover_url text default null,
  p_page_count int default null,
  p_isbn13 text default null,
  p_published_year int default null,
  p_series_id text default null,
  p_series_name text default null,
  p_series_slug text default null,
  p_series_position numeric default null,
  p_series_count int default null,
  p_status public.shelf_status default null,
  p_rating smallint default null,
  p_started_on date default null,
  p_finished_on date default null,
  p_user_book_id text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_book uuid;
  v_isbn text := case when p_isbn13 ~ '^[0-9]{13}$' then p_isbn13 end;
  v_cover text := case when p_cover_url ~ '^https://' then p_cover_url end;
  v_slug text := case when p_series_slug ~ '^[a-z0-9-]{1,200}$' then p_series_slug end;
  v_started date := p_started_on;
  v_user_book uuid;
  v_inserted boolean;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_hardcover_id is null or p_hardcover_id !~ '^[0-9]{1,12}$' then
    raise exception 'bad hardcover id' using errcode = '22023';
  end if;
  if p_title is null or char_length(trim(p_title)) = 0 then
    raise exception 'title is required' using errcode = '22023';
  end if;

  select id into v_book
  from public.books
  where hardcover_id = p_hardcover_id or (v_isbn is not null and isbn13 = v_isbn)
  order by (hardcover_id = p_hardcover_id) desc nulls last, created_at
  limit 1;

  if v_book is null then
    begin
      insert into public.books (title, authors, cover_url, page_count, isbn13, published_year, hardcover_id, created_by)
      values (
        left(trim(p_title), 500), coalesce(p_authors, '{}'), v_cover,
        case when p_page_count > 0 then p_page_count end, v_isbn, p_published_year, p_hardcover_id, auth.uid()
      )
      returning id into v_book;
    exception when unique_violation then
      select id into v_book from public.books
      where hardcover_id = p_hardcover_id or (v_isbn is not null and isbn13 = v_isbn)
      limit 1;
    end;
  end if;

  -- Fill gaps only. Identifiers only when no other row claims them.
  begin
    update public.books b
    set cover_url = coalesce(b.cover_url, v_cover),
        page_count = coalesce(b.page_count, case when p_page_count > 0 then p_page_count end),
        published_year = coalesce(b.published_year, p_published_year),
        hardcover_id = coalesce(b.hardcover_id, case when not exists (select 1 from public.books x where x.hardcover_id = p_hardcover_id) then p_hardcover_id end),
        isbn13 = coalesce(b.isbn13, case when not exists (select 1 from public.books x where x.isbn13 = v_isbn) then v_isbn end),
        series_name = coalesce(b.series_name, left(nullif(trim(p_series_name), ''), 300)),
        series_slug = coalesce(b.series_slug, v_slug),
        series_position = coalesce(b.series_position, case when p_series_position between 0 and 9999 then p_series_position end),
        series_count = coalesce(b.series_count, case when p_series_count between 1 and 10000 then p_series_count end),
        hardcover_series_id = coalesce(b.hardcover_series_id, case when p_series_id ~ '^[0-9]{1,12}$' then p_series_id end)
    where b.id = v_book;
  exception when unique_violation then
    null;
  end;

  if p_status is not null then
    if p_finished_on is not null and v_started is not null and v_started > p_finished_on then
      v_started := null;
    end if;
    insert into public.user_books (user_id, book_id, status, rating, started_on, finished_on, source, external_id, progress_percent)
    values (
      auth.uid(), v_book, p_status,
      case when p_rating between 1 and 10 then p_rating end,
      v_started,
      case when p_status = 'finished' then p_finished_on end,
      'hardcover', p_user_book_id,
      case when p_status = 'finished' then 100 else 0 end
    )
    on conflict (user_id, book_id) do update
      -- Already on the shelf: keep the reader's own status and progress, fill blanks.
      set rating = coalesce(public.user_books.rating, excluded.rating),
          started_on = coalesce(public.user_books.started_on, excluded.started_on),
          finished_on = case
            when public.user_books.status = 'finished' then coalesce(public.user_books.finished_on, excluded.finished_on)
            else public.user_books.finished_on
          end,
          external_id = coalesce(public.user_books.external_id, excluded.external_id)
    returning id, (xmax = 0) into v_user_book, v_inserted;

    -- Inserting as finished fires user_books_finished, which stamps today. Put back the
    -- real date, or none: a past read with no date counts as read but toward no year.
    if v_inserted and p_status = 'finished' then
      update public.user_books set finished_on = p_finished_on where id = v_user_book;
    end if;
  end if;

  return v_book;
end;
$$;

revoke execute on function public.import_hardcover_book(text, text, text[], text, int, text, int, text, text, text, numeric, int, public.shelf_status, smallint, date, date, text) from public, anon;
grant execute on function public.import_hardcover_book(text, text, text[], text, int, text, int, text, text, text, numeric, int, public.shelf_status, smallint, date, date, text) to authenticated;
