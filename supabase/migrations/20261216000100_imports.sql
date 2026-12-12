-- Reading history imports: Goodreads first, StoryGraph and Hardcover onto the same path next.
--
-- The website reads the export file, matches each row to a catalog book (ISBN, then Open
-- Library or Google Books by title and author, else a book made from the row itself) and
-- saves it through import_book() below. The file itself is never stored.
--
-- Rules:
--   * A book already on the reader's shelf keeps its status and progress; the import only
--     fills blanks (rating, dates, review, read count).
--   * Importing the same file again changes nothing that's already there.
--   * Imported reads log no progress events, so they never count toward today, streaks,
--     rings or reading time (achievements count them for lifetime totals only).
--   * Each import can be undone: undo_import() removes the shelf entries and custom shelves
--     it created, except entries the reader has logged progress on since.

create table public.imports (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  source public.reading_source not null,
  file_name text,
  total_rows int not null default 0,
  added int not null default 0,
  merged int not null default 0,
  created_at timestamptz not null default now(),
  finished_at timestamptz,
  undone_at timestamptz,
  constraint imports_source check (source in ('goodreads', 'storygraph', 'hardcover')),
  constraint imports_file_name check (file_name is null or char_length(file_name) <= 200),
  constraint imports_total check (total_rows between 0 and 100000)
);

create index imports_user_idx on public.imports (user_id, created_at desc);

alter table public.imports enable row level security;
-- Only the reader sees their own imports. All writes go through the functions below.
create policy imports_select_own on public.imports for select to authenticated
  using (user_id = auth.uid());
grant select on public.imports to authenticated;
grant all on public.imports to service_role;

alter table public.books
  add column goodreads_id text,
  add constraint books_goodreads_id_format check (goodreads_id is null or goodreads_id ~ '^[0-9]{1,15}$');
create unique index books_goodreads_key on public.books (goodreads_id) where goodreads_id is not null;

alter table public.user_books
  -- How many times the reader has finished it (from Goodreads/StoryGraph), when known.
  add column read_count smallint,
  -- The import that put this entry on the shelf (not set on entries it only filled in).
  add column import_id uuid references public.imports (id) on delete set null,
  -- Matched by title and author with less than full confidence: shown in "Check these".
  add column needs_check boolean not null default false,
  -- What the export called it ({"title", "authors", "pages"}), so a wrong match can be swapped back.
  add column import_original jsonb,
  add constraint user_books_read_count check (read_count is null or read_count between 0 and 1000),
  add constraint user_books_import_original check (import_original is null or (jsonb_typeof(import_original) = 'object' and pg_column_size(import_original) < 4000));

create index user_books_import_idx on public.user_books (import_id) where import_id is not null;
create index user_books_needs_check_idx on public.user_books (user_id) where needs_check;

alter table public.collections
  add column import_id uuid references public.imports (id) on delete set null;

-- ---------------------------------------------------------------------------
-- Start an import
-- ---------------------------------------------------------------------------

create function public.start_import(p_source public.reading_source, p_file_name text default null, p_total int default 0)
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
  if (select count(*) from public.imports where user_id = auth.uid() and created_at > now() - interval '1 day') >= 30 then
    raise exception 'too many imports today' using errcode = '54000';
  end if;
  insert into public.imports (source, file_name, total_rows)
  values (p_source, left(nullif(trim(p_file_name), ''), 200), greatest(0, least(coalesce(p_total, 0), 100000)))
  returning id into v_id;
  return v_id;
end;
$$;

revoke execute on function public.start_import(public.reading_source, text, int) from public, anon;
grant execute on function public.start_import(public.reading_source, text, int) to authenticated;

-- ---------------------------------------------------------------------------
-- Save one row
-- ---------------------------------------------------------------------------
--
-- p_row keys (all optional except title and status):
--   title, authors[], isbn13, goodreads_id, open_library_id, google_books_id, cover_url,
--   page_count, published_year, series_name, series_position, external_id,
--   status, rating (1-10), started_on, finished_on, read_count, format, total_pages,
--   review, review_has_spoilers, shelves[], needs_check, original {title, authors, pages}
--
-- Returns {"book_id", "user_book_id", "result": "added" | "merged"}.

create function public.import_book(p_import uuid, p_row jsonb)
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

  select coalesce(array_agg(left(trim(a), 200)) filter (where trim(a) <> ''), '{}')
  into v_authors
  from (select jsonb_array_elements_text(case when jsonb_typeof(p_row -> 'authors') = 'array' then p_row -> 'authors' else '[]'::jsonb end) as a limit 10) x;

  -- The book: by Goodreads id, ISBN, Open Library work, Google volume; else a new one.
  select id into v_book
  from public.books
  where (v_goodreads is not null and goodreads_id = v_goodreads)
     or (v_isbn is not null and isbn13 = v_isbn)
     or (v_ol is not null and open_library_id = v_ol)
     or (v_google is not null and google_books_id = v_google)
  order by (goodreads_id = v_goodreads) desc nulls last, (isbn13 = v_isbn) desc nulls last, created_at
  limit 1;

  if v_book is null then
    begin
      insert into public.books (title, authors, cover_url, page_count, isbn13, published_year, goodreads_id, open_library_id, google_books_id, series_name, series_position, created_by)
      values (v_title, v_authors, v_cover, v_pages, v_isbn, v_year, v_goodreads, v_ol, v_google, v_series, v_series_pos, auth.uid())
      returning id into v_book;
    exception when unique_violation then
      select id into v_book from public.books
      where (v_goodreads is not null and goodreads_id = v_goodreads)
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
        external_id = coalesce(ub.external_id, v_external)
    where ub.id = v_entry;
    v_result := 'merged';
    update public.imports set merged = merged + 1 where id = p_import;
  else
    insert into public.user_books (
      book_id, status, format, total_pages, rating, review, review_has_spoilers, reviewed_at,
      started_on, finished_on, read_count, source, external_id, import_id, needs_check, import_original,
      progress_percent
    )
    values (
      v_book, v_status, v_format, v_total_pages, v_rating, v_review, v_spoilers,
      case when v_rating is not null or v_review is not null then coalesce(v_finished::timestamptz, now()) end,
      v_started, v_finished, v_read_count, v_import.source, v_external, p_import, v_check,
      case when v_check then v_original end,
      case when v_status = 'finished' then 100 else 0 end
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

revoke execute on function public.import_book(uuid, jsonb) from public, anon;
grant execute on function public.import_book(uuid, jsonb) to authenticated;

create function public.finish_import(p_import uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.imports set finished_at = coalesce(finished_at, now())
  where id = p_import and user_id = auth.uid();
$$;

revoke execute on function public.finish_import(uuid) from public, anon;
grant execute on function public.finish_import(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Undo
-- ---------------------------------------------------------------------------

-- Removes what the import added. Entries the reader has logged progress on since stay (they
-- just stop belonging to the import). Returns how many shelf entries were removed.
create function public.undo_import(p_import uuid)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_removed int;
begin
  if not exists (select 1 from public.imports where id = p_import and user_id = auth.uid() and undone_at is null) then
    raise exception 'not your import' using errcode = '42501';
  end if;

  update public.user_books ub set import_id = null, needs_check = false, import_original = null
  where ub.import_id = p_import and ub.user_id = auth.uid()
    and exists (select 1 from public.progress_events e where e.user_book_id = ub.id);

  delete from public.user_books where import_id = p_import and user_id = auth.uid();
  get diagnostics v_removed = row_count;

  delete from public.collections where import_id = p_import and user_id = auth.uid();
  update public.imports set undone_at = now() where id = p_import;
  return v_removed;
end;
$$;

revoke execute on function public.undo_import(uuid) from public, anon;
grant execute on function public.undo_import(uuid) to authenticated;
