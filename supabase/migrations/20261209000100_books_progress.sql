-- Books and progress: de-duplicated book adds, and undoing a progress entry.
--
-- Add a book from a metadata search without creating duplicates.
--
-- Clients can insert into `books`, but two people adding the same title at once (or the
-- same book from Open Library and then Google Books) would race on the unique indexes.
-- This RPC matches on any known identifier first, fills in identifiers and details the
-- existing row is missing, and only inserts when nothing matches.

create function public.upsert_book(
  p_title text,
  p_authors text[] default '{}',
  p_subtitle text default null,
  p_cover_url text default null,
  p_published_year int default null,
  p_page_count int default null,
  p_isbn13 text default null,
  p_open_library_id text default null,
  p_google_books_id text default null
)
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
  if p_title is null or char_length(trim(p_title)) = 0 then
    raise exception 'title is required' using errcode = '22023';
  end if;

  select id into v_id
  from public.books
  where (p_isbn13 is not null and isbn13 = p_isbn13)
     or (p_open_library_id is not null and open_library_id = p_open_library_id)
     or (p_google_books_id is not null and google_books_id = p_google_books_id)
  order by (isbn13 = p_isbn13) desc nulls last, created_at
  limit 1;

  if v_id is null then
    begin
      insert into public.books (
        title, subtitle, authors, cover_url, published_year, page_count,
        isbn13, open_library_id, google_books_id, created_by
      )
      values (
        trim(p_title), nullif(trim(p_subtitle), ''), coalesce(p_authors, '{}'), p_cover_url, p_published_year,
        p_page_count, p_isbn13, p_open_library_id, p_google_books_id, auth.uid()
      )
      returning id into v_id;
      return v_id;
    exception when unique_violation then
      -- Someone added it a moment ago; use theirs.
      select id into v_id
      from public.books
      where (p_isbn13 is not null and isbn13 = p_isbn13)
         or (p_open_library_id is not null and open_library_id = p_open_library_id)
         or (p_google_books_id is not null and google_books_id = p_google_books_id)
      limit 1;
      return v_id;
    end;
  end if;

  -- Fill gaps only; never overwrite what's there. Each identifier is only set when no
  -- other row already claims it.
  begin
  update public.books b
  set subtitle = coalesce(b.subtitle, nullif(trim(p_subtitle), '')),
      cover_url = coalesce(b.cover_url, p_cover_url),
      published_year = coalesce(b.published_year, p_published_year),
      page_count = coalesce(b.page_count, p_page_count),
      isbn13 = coalesce(b.isbn13, case when not exists (select 1 from public.books x where x.isbn13 = p_isbn13) then p_isbn13 end),
      open_library_id = coalesce(b.open_library_id, case when not exists (select 1 from public.books x where x.open_library_id = p_open_library_id) then p_open_library_id end),
      google_books_id = coalesce(b.google_books_id, case when not exists (select 1 from public.books x where x.google_books_id = p_google_books_id) then p_google_books_id end)
  where b.id = v_id;
  exception when unique_violation then
    null; -- lost a race to fill an identifier; the book itself is fine
  end;
  return v_id;
end;
$$;

revoke execute on function public.upsert_book(text, text[], text, text, int, int, text, text, text) from public, anon;
grant execute on function public.upsert_book(text, text[], text, text, int, int, text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Undoing a progress entry: the shelf falls back to the latest remaining event, so a
-- mistaken "page 300" can't leave someone's spoiler position stuck too far ahead.
-- ---------------------------------------------------------------------------

create function app.progress_events_unapply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_latest public.progress_events%rowtype;
begin
  select * into v_latest
  from public.progress_events
  where user_book_id = old.user_book_id
  order by created_at desc, id desc
  limit 1;

  update public.user_books ub
  set progress_percent = coalesce(v_latest.percent, 0),
      status = case
        when v_latest.percent >= 100 then 'finished'::public.shelf_status
        when ub.status = 'finished' then 'reading'::public.shelf_status
        else ub.status
      end,
      finished_on = case when v_latest.percent >= 100 then ub.finished_on end
  where ub.id = old.user_book_id;
  return old;
end;
$$;

create trigger progress_events_unapply after delete on public.progress_events
  for each row execute function app.progress_events_unapply();
