-- Audible imports: the library list and listening history in Amazon's "Request your data"
-- download (thread "Import a reader's Audible library", 2026-12-19).
--
-- An Audible import is saved with source 'goodreads' and origin 'audible'. Every streak, league,
-- stats and achievements query already leaves the three import sources out of real reading, so
-- a fourth source would have to be added to each of them; origin only tells the imports list
-- (and the import engine) where the file came from. user_books and progress rows never show
-- their source to anyone.
--
-- import_book() learns three more keys (the rest is unchanged from 20270103000100_csv_imports.sql):
--   audible_asin      Audible's id: matches the catalog book by books.audible_asin, and fills it
--                     on the book when no other book claims it
--   audio_seconds     the audiobook's length, filled on the book when it has none
--   progress_percent  how far into a book still being listened to (new shelf entries only)

alter table public.imports
  add column origin text,
  add constraint imports_origin check (origin is null or origin = 'audible');

drop function public.start_import(public.reading_source, text, int);

create function public.start_import(p_source public.reading_source, p_file_name text default null, p_total int default 0, p_origin text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_source not in ('goodreads', 'storygraph', 'hardcover') then
    raise exception 'unknown import source' using errcode = '22023';
  end if;
  if p_origin is not null and (p_origin <> 'audible' or p_source <> 'goodreads') then
    raise exception 'unknown import origin' using errcode = '22023';
  end if;
  if (select count(*) from public.imports where user_id = auth.uid() and created_at > now() - interval '1 day') >= 30 then
    raise exception 'too many imports today' using errcode = '54000';
  end if;
  insert into public.imports (source, origin, file_name, total_rows)
  values (p_source, p_origin, left(nullif(trim(p_file_name), ''), 200), greatest(0, least(coalesce(p_total, 0), 100000)))
  returning id into v_id;
  return v_id;
end;
$$;

revoke execute on function public.start_import(public.reading_source, text, int, text) from public, anon;
grant execute on function public.start_import(public.reading_source, text, int, text) to authenticated;

create or replace function public.import_book(p_import uuid, p_row jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_import public.imports;
  v_title text := left(trim(p_row ->> 'title'), 500);
  v_authors text[];
  v_isbn text := case when p_row ->> 'isbn13' ~ '^[0-9]{13}$' then p_row ->> 'isbn13' end;
  v_goodreads text := case when p_row ->> 'goodreads_id' ~ '^[0-9]{1,15}$' then p_row ->> 'goodreads_id' end;
  v_hardcover text := case when p_row ->> 'hardcover_id' ~ '^[0-9]{1,12}$' then p_row ->> 'hardcover_id' end;
  v_asin text := case when p_row ->> 'audible_asin' ~ '^[0-9A-Z]{10}$' then p_row ->> 'audible_asin' end;
  v_audio_seconds int;
  v_progress numeric;
  v_ol text := case when p_row ->> 'open_library_id' ~ '^OL[0-9]{1,12}[MW]$' then p_row ->> 'open_library_id' end;
  v_google text := case when p_row ->> 'google_books_id' ~ '^[A-Za-z0-9_-]{1,40}$' then p_row ->> 'google_books_id' end;
  v_cover text := case when p_row ->> 'cover_url' ~ '^https://' then left(p_row ->> 'cover_url', 1000) end;
  v_pages int;
  v_year int;
  v_series text := left(nullif(trim(p_row ->> 'series_name'), ''), 300);
  v_series_pos numeric;
  v_status public.shelf_status;
  v_rating smallint;
  v_started date;
  v_finished date;
  v_read_count smallint;
  v_format public.reading_format;
  v_moods text[];
  v_pace public.book_pace;
  v_total_pages int;
  v_review text := left(nullif(trim(p_row ->> 'review'), ''), 5000);
  v_spoilers boolean := coalesce((p_row ->> 'review_has_spoilers')::boolean, false);
  v_check boolean := coalesce((p_row ->> 'needs_check')::boolean, false);
  v_original jsonb := case when jsonb_typeof(p_row -> 'original') = 'object' then p_row -> 'original' end;
  v_external text := left(nullif(trim(p_row ->> 'external_id'), ''), 100);
  v_book uuid;
  v_entry uuid;
  v_existing public.user_books;
  v_result text;
  v_shelf text;
  v_collection uuid;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select * into v_import from public.imports where id = p_import and user_id = auth.uid();
  if not found or v_import.undone_at is not null then
    raise exception 'not your import' using errcode = '42501';
  end if;
  if v_title is null or v_title = '' then
    raise exception 'title is required' using errcode = '22023';
  end if;

  -- Loose values become null rather than failing the whole row.
  begin v_status := (p_row ->> 'status')::public.shelf_status; exception when others then v_status := null; end;
  if v_status is null then
    raise exception 'status is required' using errcode = '22023';
  end if;
  begin v_format := (p_row ->> 'format')::public.reading_format; exception when others then v_format := null; end;
  begin v_pages := (p_row ->> 'page_count')::int; exception when others then v_pages := null; end;
  begin v_year := (p_row ->> 'published_year')::int; exception when others then v_year := null; end;
  begin v_series_pos := (p_row ->> 'series_position')::numeric; exception when others then v_series_pos := null; end;
  begin v_rating := (p_row ->> 'rating')::smallint; exception when others then v_rating := null; end;
  begin v_started := (p_row ->> 'started_on')::date; exception when others then v_started := null; end;
  begin v_finished := (p_row ->> 'finished_on')::date; exception when others then v_finished := null; end;
  begin v_read_count := (p_row ->> 'read_count')::smallint; exception when others then v_read_count := null; end;
  begin v_total_pages := (p_row ->> 'total_pages')::int; exception when others then v_total_pages := null; end;
  begin v_pace := (p_row ->> 'pace')::public.book_pace; exception when others then v_pace := null; end;
  begin v_audio_seconds := (p_row ->> 'audio_seconds')::int; exception when others then v_audio_seconds := null; end;
  begin v_progress := round((p_row ->> 'progress_percent')::numeric, 2); exception when others then v_progress := null; end;

  if v_pages is not null and v_pages not between 1 and 50000 then v_pages := null; end if;
  if v_total_pages is not null and v_total_pages not between 1 and 50000 then v_total_pages := null; end if;
  if v_year is not null and v_year not between 1 and 3000 then v_year := null; end if;
  if v_series_pos is not null and v_series_pos not between 0 and 9999 then v_series_pos := null; end if;
  if v_rating is not null and v_rating not between 1 and 10 then v_rating := null; end if;
  if v_read_count is not null and v_read_count not between 0 and 1000 then v_read_count := null; end if;
  if v_finished > current_date + 1 then v_finished := null; end if;
  if v_started > current_date + 1 then v_started := null; end if;
  if v_status <> 'finished' then v_finished := null; end if;
  if v_started is not null and v_finished is not null and v_started > v_finished then v_started := null; end if;
  if v_review is null then v_spoilers := false; end if;
  if v_audio_seconds is not null and v_audio_seconds not between 1 and 999999 then v_audio_seconds := null; end if;
  if v_progress is not null and (v_progress not between 0 and 100 or v_status <> 'reading') then v_progress := null; end if;

  select coalesce(array_agg(left(trim(a), 200)) filter (where trim(a) <> ''), '{}')
  into v_authors
  from (select jsonb_array_elements_text(case when jsonb_typeof(p_row -> 'authors') = 'array' then p_row -> 'authors' else '[]'::jsonb end) as a limit 10) x;

  -- Moods in Book Worms' own words only, five at most (the column's rule).
  select coalesce(array_agg(m), '{}')
  into v_moods
  from (
    select distinct lower(trim(x)) as m
    from jsonb_array_elements_text(case when jsonb_typeof(p_row -> 'moods') = 'array' then p_row -> 'moods' else '[]'::jsonb end) x
    where lower(trim(x)) = any (array[
      'adventurous', 'challenging', 'dark', 'emotional', 'funny', 'hopeful', 'informative',
      'inspiring', 'lighthearted', 'mysterious', 'reflective', 'relaxing', 'sad', 'tense'
    ])
    order by 1
    limit 5
  ) picked;

  -- The book: by Goodreads, Hardcover or Audible id, ISBN, Open Library work, Google volume; else a new one.
  select id into v_book
  from public.books
  where (v_goodreads is not null and goodreads_id = v_goodreads)
     or (v_hardcover is not null and hardcover_id = v_hardcover)
     or (v_asin is not null and audible_asin = v_asin)
     or (v_isbn is not null and isbn13 = v_isbn)
     or (v_ol is not null and open_library_id = v_ol)
     or (v_google is not null and google_books_id = v_google)
  order by (goodreads_id = v_goodreads) desc nulls last, (hardcover_id = v_hardcover) desc nulls last, (audible_asin = v_asin) desc nulls last, (isbn13 = v_isbn) desc nulls last, created_at
  limit 1;

  if v_book is null then
    begin
      insert into public.books (title, authors, cover_url, page_count, isbn13, published_year, goodreads_id, hardcover_id, audible_asin, audio_seconds, open_library_id, google_books_id, series_name, series_position, created_by)
      values (v_title, v_authors, v_cover, v_pages, v_isbn, v_year, v_goodreads, v_hardcover, v_asin, v_audio_seconds, v_ol, v_google, v_series, v_series_pos, auth.uid())
      returning id into v_book;
    exception when unique_violation then
      select id into v_book from public.books
      where (v_goodreads is not null and goodreads_id = v_goodreads)
         or (v_hardcover is not null and hardcover_id = v_hardcover)
         or (v_asin is not null and audible_asin = v_asin)
         or (v_isbn is not null and isbn13 = v_isbn)
         or (v_ol is not null and open_library_id = v_ol)
         or (v_google is not null and google_books_id = v_google)
      limit 1;
    end;
  end if;

  -- Fill gaps only. Identifiers only when no other row claims them.
  begin
    update public.books b
    set cover_url = coalesce(b.cover_url, v_cover),
        page_count = coalesce(b.page_count, v_pages),
        published_year = coalesce(b.published_year, v_year),
        authors = case when b.authors = '{}' then v_authors else b.authors end,
        series_name = coalesce(b.series_name, v_series),
        series_position = case when b.series_name is null then coalesce(b.series_position, v_series_pos) else b.series_position end,
        goodreads_id = coalesce(b.goodreads_id, case when not exists (select 1 from public.books x where x.goodreads_id = v_goodreads) then v_goodreads end),
        hardcover_id = coalesce(b.hardcover_id, case when not exists (select 1 from public.books x where x.hardcover_id = v_hardcover) then v_hardcover end),
        audible_asin = coalesce(b.audible_asin, case when not exists (select 1 from public.books x where x.audible_asin = v_asin) then v_asin end),
        audio_seconds = coalesce(b.audio_seconds, v_audio_seconds),
        isbn13 = coalesce(b.isbn13, case when not exists (select 1 from public.books x where x.isbn13 = v_isbn) then v_isbn end),
        open_library_id = coalesce(b.open_library_id, case when not exists (select 1 from public.books x where x.open_library_id = v_ol) then v_ol end),
        google_books_id = coalesce(b.google_books_id, case when not exists (select 1 from public.books x where x.google_books_id = v_google) then v_google end)
    where b.id = v_book;
  exception when unique_violation then
    null;
  end;

  select * into v_existing from public.user_books where user_id = auth.uid() and book_id = v_book;

  if found then
    -- Already on the shelf: the reader's own status and progress win; fill blanks only.
    v_entry := v_existing.id;
    update public.user_books ub
    set rating = coalesce(ub.rating, v_rating),
        started_on = case when ub.started_on is null and (ub.finished_on is null or v_started <= ub.finished_on) then v_started else ub.started_on end,
        finished_on = case
          when ub.status = 'finished' and ub.finished_on is null and (ub.started_on is null or v_finished >= ub.started_on) then v_finished
          else ub.finished_on
        end,
        read_count = coalesce(ub.read_count, v_read_count),
        total_pages = coalesce(ub.total_pages, v_total_pages),
        review = coalesce(ub.review, v_review),
        review_has_spoilers = case when ub.review is null and v_review is not null then v_spoilers else ub.review_has_spoilers end,
        moods = case when ub.moods = '{}' then v_moods else ub.moods end,
        pace = coalesce(ub.pace, v_pace),
        external_id = coalesce(ub.external_id, v_external)
    where ub.id = v_entry;
    v_result := 'merged';
    update public.imports set merged = merged + 1 where id = p_import;
  else
    insert into public.user_books (
      book_id, status, format, total_pages, rating, review, review_has_spoilers, moods, pace, reviewed_at,
      started_on, finished_on, read_count, source, external_id, import_id, needs_check, import_original,
      progress_percent
    )
    values (
      v_book, v_status, v_format, v_total_pages, v_rating, v_review, v_spoilers, v_moods, v_pace,
      case when v_rating is not null or v_review is not null or v_moods <> '{}' or v_pace is not null then coalesce(v_finished::timestamptz, now()) end,
      v_started, v_finished, v_read_count, v_import.source, v_external, p_import, v_check,
      case when v_check then v_original end,
      case when v_status = 'finished' then 100 else coalesce(v_progress, 0) end
    )
    returning id into v_entry;
    -- Inserting as finished fires user_books_finished, which stamps today. Put back the
    -- real date, or none: a past read with no date counts as read but toward no year.
    if v_status = 'finished' then
      update public.user_books set finished_on = v_finished where id = v_entry;
    end if;
    v_result := 'added';
    update public.imports set added = added + 1 where id = p_import;
  end if;

  -- Custom shelves, merged by name with the reader's own. Past the shelf limit they're skipped.
  if jsonb_typeof(p_row -> 'shelves') = 'array' then
    for v_shelf in
      select distinct left(btrim(s), 60) from jsonb_array_elements_text(p_row -> 'shelves') s
      where char_length(btrim(s)) between 1 and 60
      limit 20
    loop
      select id into v_collection from public.collections
      where user_id = auth.uid() and lower(btrim(name)) = lower(v_shelf);
      if v_collection is null then
        begin
          insert into public.collections (user_id, name, import_id) values (auth.uid(), v_shelf, p_import)
          returning id into v_collection;
        exception when others then
          v_collection := null;
        end;
      end if;
      if v_collection is not null then
        insert into public.collection_books (collection_id, user_book_id) values (v_collection, v_entry)
        on conflict do nothing;
      end if;
    end loop;
  end if;

  return jsonb_build_object('book_id', v_book, 'user_book_id', v_entry, 'result', v_result);
end;
$$;
