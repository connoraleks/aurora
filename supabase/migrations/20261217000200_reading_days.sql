-- What the signed-in reader read each day, added up in the database.
--
-- Home, Stats, Library and the app's Stats screen used to download every progress event
-- the reader had ever logged (1,000 per request, one request after another) and add them
-- up in TypeScript. That grows forever: ~100 events per book read in the app. This returns
-- one row per active day instead, using the same rules as dailyActivity() in
-- src/domain/stats.ts (keep the two in step; supabase/tests/stats.test.ts compares them):
--
-- * A day's reading is how far past the furthest point reached in that book the reader got.
--   Going back, or returning to where they were, counts nothing.
-- * After a book is finished, a move back below 100% starts a re-read, counted from there.
-- * A book whose first entry is already the finish counts nothing.
-- * Imports (Goodreads, StoryGraph, Hardcover) move the furthest point but count nothing.
-- * Pages come from paper and ebook entries when the copy's page count is known (the
--   reader's own total_pages, else the book's), listening time from audiobook entries
--   when total_seconds is known. Percent always counts.

create function app.reading_contributions(p_tz text)
returns table (day date, pages double precision, seconds double precision, percent double precision)
language plpgsql
stable
set search_path = ''
as $$
declare
  e record;
  v_book uuid;
  v_seen boolean := false;
  v_high double precision := 0;
  v_delta double precision;
begin
  for e in
    select pe.user_book_id, pe.format, pe.percent::double precision as p, pe.source, pe.created_at,
      coalesce(ub.total_pages, b.page_count) as copy_pages, ub.total_seconds as copy_seconds
    from public.progress_events pe
    join public.user_books ub on ub.id = pe.user_book_id
    join public.books b on b.id = ub.book_id
    where pe.user_id = auth.uid()
    order by pe.user_book_id, pe.created_at, pe.id
  loop
    if v_book is distinct from e.user_book_id then
      v_book := e.user_book_id;
      v_seen := false;
      v_high := 0;
    end if;
    if not v_seen and e.p >= 100 then
      v_seen := true;
      v_high := 100;
      continue;
    end if;
    v_seen := true;
    if v_high >= 100 and e.p < 100 then
      v_high := e.p;
    end if;
    v_delta := e.p - v_high;
    v_high := greatest(v_high, e.p);
    if v_delta <= 0 or e.source in ('goodreads', 'storygraph', 'hardcover') then
      continue;
    end if;
    day := (e.created_at at time zone p_tz)::date;
    pages := case when e.format <> 'audiobook' and coalesce(e.copy_pages, 0) <> 0 then v_delta / 100 * e.copy_pages else 0 end;
    seconds := case when e.format = 'audiobook' and coalesce(e.copy_seconds, 0) <> 0 then v_delta / 100 * e.copy_seconds else 0 end;
    percent := v_delta;
    return next;
  end loop;
end;
$$;

create function public.reading_days(p_tz text default 'UTC')
returns table (day date, pages int, seconds int, percent double precision)
language sql
stable
set search_path = ''
as $$
  select c.day, round(sum(c.pages))::int, round(sum(c.seconds))::int, round(sum(c.percent) * 100) / 100
  from app.reading_contributions(p_tz) c
  group by c.day
  order by c.day;
$$;

revoke execute on function app.reading_contributions(text) from public, anon;
grant execute on function app.reading_contributions(text) to authenticated;
revoke execute on function public.reading_days(text) from public, anon;
grant execute on function public.reading_days(text) to authenticated;
