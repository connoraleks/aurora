-- Reading history: every log entry of a span of days, with what it counted toward that day.
--
-- A day's totals (reading_days) are added up from what each entry moved the reader past
-- their furthest point. The history screen lists the entries under the day, so each entry
-- needs its own share, from the same rule: app.reader_contributions now says which entry
-- each row came from, and public.reading_log joins that to the entries themselves.

drop function app.reader_contributions(uuid, text);

create function app.reader_contributions(p_user uuid, p_tz text)
returns table (
  day date,
  pages double precision,
  seconds double precision,
  listened_pages double precision,
  percent double precision,
  minutes double precision,
  -- The log entry this row came from (progress_events.id).
  event_id bigint
)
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
    select pe.id as entry, pe.user_book_id, pe.format, pe.percent::double precision as p, pe.source, pe.created_at, pe.minutes as timed,
      coalesce(ub.total_pages, b.page_count) as copy_pages, ub.total_seconds as copy_seconds
    from public.progress_events pe
    join public.user_books ub on ub.id = pe.user_book_id
    join public.books b on b.id = ub.book_id
    where pe.user_id = p_user
    order by pe.user_book_id, pe.created_at, pe.id
  loop
    if v_book is distinct from e.user_book_id then
      v_book := e.user_book_id;
      v_seen := false;
      v_high := 0;
    end if;
    if e.source in ('goodreads', 'storygraph', 'hardcover') then
      -- Imports move the furthest point but never count as reading on the day they land.
      if not v_seen and e.p >= 100 then
        v_seen := true;
        v_high := 100;
        continue;
      end if;
      v_seen := true;
      if v_high >= 100 and e.p < 100 then
        v_high := e.p;
      end if;
      v_high := greatest(v_high, e.p);
      continue;
    end if;
    day := (e.created_at at time zone p_tz)::date;
    event_id := e.entry;
    if not v_seen and e.p >= 100 then
      v_seen := true;
      v_high := 100;
      -- A finish as the first log counts no progress, but a timed sitting still counts its time.
      if e.timed is not null then
        pages := 0; seconds := 0; listened_pages := 0; percent := 0; minutes := e.timed;
        return next;
      end if;
      continue;
    end if;
    v_seen := true;
    if v_high >= 100 and e.p < 100 then
      v_high := e.p;
    end if;
    v_delta := e.p - v_high;
    v_high := greatest(v_high, e.p);
    if v_delta <= 0 then
      if e.timed is not null then
        pages := 0; seconds := 0; listened_pages := 0; percent := 0; minutes := e.timed;
        return next;
      end if;
      continue;
    end if;
    pages := case when e.format <> 'audiobook' and coalesce(e.copy_pages, 0) <> 0 then v_delta / 100 * e.copy_pages else 0 end;
    seconds := case when e.format = 'audiobook' and coalesce(e.copy_seconds, 0) <> 0 then v_delta / 100 * e.copy_seconds else 0 end;
    listened_pages := case when e.format = 'audiobook' then v_delta / 100 * coalesce(nullif(e.copy_pages, 0), 300) else 0 end;
    percent := v_delta;
    minutes := coalesce(e.timed::double precision, seconds / 60);
    return next;
  end loop;
end;
$$;

revoke execute on function app.reader_contributions(uuid, text) from public, anon;
grant execute on function app.reader_contributions(uuid, text) to authenticated;

-- The reader's own log entries from p_from to p_to (days in p_tz), newest first, each with
-- the page of the entry before it in the same book (for "+22 pages") and what it counted
-- toward its day: zero for an entry that moved nothing forward. Entries an import brought
-- in are left out: they say where a book stood, not what was read that day. The cover is
-- the reader's own (cover_for).
create function public.reading_log(p_tz text, p_from date, p_to date)
returns table (
  id bigint,
  created_at timestamptz,
  day date,
  user_book_id uuid,
  book_id uuid,
  title text,
  cover_url text,
  format public.reading_format,
  percent numeric,
  page int,
  position_seconds int,
  chapter_label text,
  note text,
  minutes int,
  previous_page int,
  counted_pages double precision,
  counted_seconds double precision,
  counted_listened_pages double precision,
  counted_percent double precision,
  counted_minutes double precision
)
language sql
stable
set search_path = ''
as $$
  with mine as (
    select pe.id, pe.created_at, (pe.created_at at time zone p_tz)::date as day, pe.user_book_id, pe.book_id,
      pe.format, pe.percent, pe.page, pe.position_seconds, pe.chapter_label, pe.note, pe.minutes, pe.source,
      lag(pe.page) over (partition by pe.user_book_id order by pe.created_at, pe.id) as previous_page
    from public.progress_events pe
    where pe.user_id = (select auth.uid())
  )
  select m.id, m.created_at, m.day, m.user_book_id, m.book_id, b.title, public.cover_for(m.book_id, (select auth.uid())),
    m.format, m.percent, m.page, m.position_seconds, m.chapter_label, m.note, m.minutes::int, m.previous_page,
    coalesce(c.pages, 0), coalesce(c.seconds, 0), coalesce(c.listened_pages, 0), coalesce(c.percent, 0), coalesce(c.minutes, 0)
  from mine m
  join public.books b on b.id = m.book_id
  left join app.reader_contributions((select auth.uid()), p_tz) c on c.event_id = m.id
  where m.day between p_from and p_to
    and m.source not in ('goodreads', 'storygraph', 'hardcover')
  order by m.created_at desc, m.id desc;
$$;

revoke execute on function public.reading_log(text, date, date) from public, anon;
grant execute on function public.reading_log(text, date, date) to authenticated;
