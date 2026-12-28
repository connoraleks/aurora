-- How a book was read is what the reader says or does, never a guess.
--
-- * Marking a book finished, or logging it, sends a format along with the entry ("physical" when
--   nobody said), and that used to become the book's format. Now "physical" on an entry labels
--   nothing. The apps save a format the reader picks on the book itself.
-- * An entry remembers whether the reader was following the audiobook (Listening on the iPhone),
--   and the Reader portrait counts that part of the book half ebook, half audiobook.

/** The reader's audiobook was playing along: this stretch was read and listened to at once. */
alter table public.progress_events add column read_along boolean not null default false;

-- Same as before (main_book migration), but for the format. The first time a book is read in the
-- app beats what it was marked with on the way in (an import, "I usually read"); after that, the
-- reader's own pick stays.
create or replace function app.progress_events_apply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.user_books ub
  set progress_percent = new.percent,
      format = case
        when ub.format is null and (new.source = 'in_app' or new.format <> 'physical') then new.format
        when new.source = 'in_app' and not exists (
          select 1 from public.progress_events e
          where e.user_book_id = ub.id and e.id <> new.id and e.source not in ('goodreads', 'storygraph', 'hardcover')
        ) then new.format
        else ub.format
      end,
      status = case
        when new.percent >= 100 then 'finished'::public.shelf_status
        when ub.status in ('want_to_read', 'finished', 'did_not_finish') then 'reading'::public.shelf_status
        else ub.status
      end,
      started_on = coalesce(ub.started_on, (new.created_at at time zone 'utc')::date),
      finished_on = case
        when new.percent >= 100 then coalesce(ub.finished_on, (new.created_at at time zone 'utc')::date)
        else null
      end,
      last_active_at = case
        when new.source in ('goodreads', 'storygraph', 'hardcover') then ub.last_active_at
        else greatest(ub.last_active_at, coalesce(new.recorded_at, now()))
      end
  where ub.id = new.user_book_id;
  return new;
end;
$$;

-- Same as before (read_shelf_order migration), and saying how you read a book is not an update to it
-- either: setting the format on a shelf of old books keeps their order.
create or replace function app.user_books_library_order()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status is distinct from old.status
     or (new.status = 'finished' and extract(year from new.finished_on) is distinct from extract(year from old.finished_on)) then
    new.library_position := 0;
  end if;
  if new.status is distinct from old.status then
    new.read_position := 0;
  end if;
  -- Only a change of status takes a book out of its stack (unless this update moves it).
  if new.status is distinct from old.status and new.stack_id is not distinct from old.stack_id then
    new.stack_id := null;
  end if;
  if new.stack_id is distinct from old.stack_id then
    -- A book starts unplaced in a stack it joins, and keeps no place from one it left.
    if new.stack_position is not distinct from old.stack_position then
      new.stack_position := 0;
    end if;
    if new.stack_id is not null
       and not exists (select 1 from public.book_stacks s where s.id = new.stack_id and s.user_id = new.user_id) then
      raise exception 'not your stack' using errcode = '42501';
    end if;
  end if;
  if new.stack_id is null then
    new.stack_position := 0;
  end if;
  -- Rearranging and stacking are not updates to the book.
  if (to_jsonb(new) - 'library_position' - 'read_position' - 'stack_id' - 'stack_position' - 'last_active_at' - 'format' - 'updated_at')
     = (to_jsonb(old) - 'library_position' - 'read_position' - 'stack_id' - 'stack_position' - 'last_active_at' - 'format' - 'updated_at') then
    new.updated_at := old.updated_at;
  end if;
  return new;
end;
$$;

-- Same as before (undo_shelf_moves migration), keeping read_along on the entries it puts back.
create or replace function public.undo_shelf_move(p_user_book uuid, p_point jsonb)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_was public.user_books%rowtype := jsonb_populate_record(null::public.user_books, p_point);
  v_finish public.progress_events%rowtype := jsonb_populate_record(null::public.progress_events, nullif(p_point -> 'finish', 'null'));
  v_left public.shelf_status;
begin
  select status into v_left from public.user_books where id = p_user_book and user_id = (select auth.uid());
  if v_left is null or v_was.status is null then
    raise exception 'not your shelf entry' using errcode = '42501';
  end if;

  -- The reading log first: its triggers move the book too, and the lines below have the last word.
  -- A finish that goes leaves its note and minutes behind, at the place the book goes back to.
  with gone as (
    delete from public.progress_events
    where user_book_id = p_user_book and percent >= 100
      and not (p_point -> 'finishes') @> to_jsonb(id)
    returning *
  )
  insert into public.progress_events (user_book_id, format, percent, source, note, minutes, read_along, created_at)
  select user_book_id, format, v_was.progress_percent, source, note, minutes, read_along, created_at
  from gone where note is not null or minutes is not null;
  if v_finish.id is not null and not exists (
    select 1 from public.progress_events where id = v_finish.id and percent >= 100
  ) then
    delete from public.progress_events where id = v_finish.id and user_book_id = p_user_book;
    insert into public.progress_events (user_book_id, format, percent, page, position_seconds, chapter_label, source, note, minutes, read_along, created_at)
    values (p_user_book, v_finish.format, 100, v_finish.page, v_finish.position_seconds, v_finish.chapter_label, v_finish.source, v_finish.note, v_finish.minutes, coalesce(v_finish.read_along, false), v_finish.created_at);
  end if;

  update public.user_books set status = v_was.status where id = p_user_book and status <> v_was.status;
  update public.user_books
  set progress_percent = v_was.progress_percent,
      started_on = v_was.started_on,
      finished_on = v_was.finished_on,
      last_active_at = v_was.last_active_at,
      library_position = v_was.library_position,
      read_position = v_was.read_position,
      -- A stack that emptied when the book left is gone, and stays gone.
      stack_id = (select s.id from public.book_stacks s where s.id = v_was.stack_id and s.user_id = (select auth.uid()))
  where id = p_user_book;
  update public.user_books set stack_position = v_was.stack_position
  where id = p_user_book and stack_id is not null;

  -- Coming back to Reading now put the book first; the ones it passed move up again.
  if v_was.status = 'reading' and v_left <> 'reading' then
    update public.user_books set library_position = library_position - 1
    where user_id = (select auth.uid()) and status = 'reading' and id <> p_user_book
      and library_position between 2 and v_was.library_position;
  end if;

  if p_point ->> 'finish_by' is not null then
    insert into public.finish_goals (user_book_id, finish_by, remind)
    values (p_user_book, (p_point ->> 'finish_by')::date, coalesce((p_point ->> 'remind')::boolean, true))
    on conflict (user_book_id) do nothing;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reader portrait
-- ---------------------------------------------------------------------------

-- Same as before (public_page migration), plus 'format_parts'.
create or replace function app.reader_portrait_json(p_user uuid, p_tz text, p_mine boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select
      -- The reader's own zone when the app has it (a friend's night is their night), else the viewer's.
      coalesce(
        (select s.time_zone from public.user_settings s where s.user_id = p_user and app.is_time_zone(s.time_zone)),
        app.valid_tz(p_tz)
      ) as tz,
      not coalesce((select s.bookcase_show_dates from public.user_settings s where s.user_id = p_user), true) as hides_dates,
      p_mine as mine
  ),
  -- Finished books; single comic issues aren't books (app.counts_as_book).
  finished as (
    select
      ub.id,
      ub.format,
      ub.started_on,
      ub.finished_on,
      coalesce(ub.total_pages, b.page_count) as pages,
      b.comic_kind,
      coalesce(ub.own_genre, b.subjects[1], case when b.comic_kind is not null then 'graphic-novels' end) as genre,
      -- own_series_name: null = the catalog's series, '' = "not in a series".
      case
        when ub.own_series_name = '' then null
        else nullif(lower(btrim(coalesce(ub.own_series_name, b.series_name))), '')
      end as series,
      coalesce(ub.own_series_position, b.series_position) as series_position,
      case when ub.own_series_name is null then b.series_count end as series_count,
      ub.private
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user
      and ub.status = 'finished'
      and b.comic_kind is distinct from 'issue'
  ),
  -- How much of each finished book was followed with its audiobook: the share of what the log
  -- gained with Listening on. Only books with any are worked out.
  followed as (
    select g.user_book_id, round(sum(g.gained) filter (where g.read_along) / nullif(sum(g.gained), 0), 2) as share
    from (
      select e.user_book_id, e.read_along, e.source,
        greatest(e.percent - coalesce(lag(e.percent) over (partition by e.user_book_id order by e.created_at, e.id), 0), 0) as gained
      from public.progress_events e
      where e.user_book_id in (
        select a.user_book_id from public.progress_events a join finished f on f.id = a.user_book_id where a.read_along
      )
    ) g
    where g.source not in ('goodreads', 'storygraph', 'hardcover')
    group by g.user_book_id
  ),
  -- Each book as one whole: its followed part is half ebook and half audiobook, the rest is the
  -- format it's marked with. A book with no format has only its followed part.
  shares as (
    select f.format, coalesce(w.share, 0) as followed
    from finished f left join followed w on w.user_book_id = f.id
  ),
  -- Genres and series say what kind of book it was, so a private book is in them for its
  -- reader only. The plain counts (books, formats, length, pace) still include it.
  named as (
    select f.* from finished f, me m where m.mine or not f.private
  ),
  genres as (
    select f.genre as slug, count(*)::int as books
    from named f
    where f.genre is not null
    group by f.genre
    order by count(*) desc, f.genre
    limit 3
  ),
  series as (
    select
      f.series,
      count(*)::int as books,
      -- Read start to finish: every numbered book of a series whose length the catalog knows.
      coalesce(
        max(f.series_count) is not null
          and count(distinct f.series_position) filter (
            where f.series_position >= 1 and f.series_position = floor(f.series_position)
          ) >= max(f.series_count),
        false
      ) as complete
    from named f
    where f.series is not null
    group by f.series
  ),
  -- Days from the first page to the last, for books with both dates that make sense.
  spans as (
    select (f.finished_on - f.started_on + 1) as days
    from finished f
    where f.started_on is not null
      and f.finished_on >= f.started_on
      and f.finished_on - f.started_on <= 365
  ),
  -- Each part of each day the reader logged progress in, over the last year.
  logged as (
    select distinct
      l.local_at::date as day,
      case
        when extract(hour from l.local_at) between 5 and 11 then 'morning'
        when extract(hour from l.local_at) between 12 and 16 then 'afternoon'
        when extract(hour from l.local_at) between 17 and 21 then 'evening'
        else 'night'
      end as part
    from (
      select e.created_at at time zone m.tz as local_at
      from public.progress_events e, me m
      where e.user_id = p_user
        and e.source not in ('goodreads', 'storygraph', 'hardcover')
        and e.created_at > now() - interval '365 days'
    ) l
  )
  select jsonb_build_object(
    'books', (select count(*)::int from finished),
    'genres', coalesce((select jsonb_agg(jsonb_build_object('slug', g.slug, 'books', g.books) order by g.books desc, g.slug) from genres g), '[]'::jsonb),
    'genre_books', (select count(*)::int from named f where f.genre is not null),
    'formats', (
      select jsonb_build_object(
        'physical', count(*) filter (where f.format = 'physical')::int,
        'ebook', count(*) filter (where f.format = 'ebook')::int,
        'audiobook', count(*) filter (where f.format = 'audiobook')::int
      )
      from finished f
    ),
    -- The same with books followed with their audiobook split, in thousandths of a book so the
    -- sums are exact. 'formats' stays as it was for apps that don't know this.
    'format_parts', (
      select jsonb_build_object(
        'physical', coalesce(sum(1000 - s.followed * 1000) filter (where s.format = 'physical'), 0)::int,
        'ebook', (coalesce(sum(1000 - s.followed * 1000) filter (where s.format = 'ebook'), 0) + coalesce(sum(s.followed), 0) * 500)::int,
        'audiobook', (coalesce(sum(1000 - s.followed * 1000) filter (where s.format = 'audiobook'), 0) + coalesce(sum(s.followed), 0) * 500)::int
      )
      from shares s
    ),
    'length', (
      select case when count(*) > 0 then
        jsonb_build_object('median_pages', round(percentile_cont(0.5) within group (order by f.pages))::int, 'books', count(*)::int)
      end
      from finished f
      where f.pages > 0 and f.comic_kind is null
    ),
    'series', (
      select jsonb_build_object(
        'started', count(*)::int,
        'continued', count(*) filter (where s.books >= 2)::int,
        'completed', count(*) filter (where s.complete)::int,
        'books', coalesce(sum(s.books), 0)::int
      )
      from series s
    ),
    'pace', (
      select case when m.hides_dates and not m.mine then null else
        jsonb_build_object(
          'median_days', (select round(percentile_cont(0.5) within group (order by sp.days))::int from spans sp),
          'dated_books', (select count(*)::int from spans),
          'last_year', (select count(*)::int from finished f where f.finished_on > (now() at time zone m.tz)::date - 365)
        )
      end
      from me m
    ),
    'hours', (
      select case when m.hides_dates and not m.mine then null else
        (
          select jsonb_build_object(
            'morning', count(*) filter (where l.part = 'morning')::int,
            'afternoon', count(*) filter (where l.part = 'afternoon')::int,
            'evening', count(*) filter (where l.part = 'evening')::int,
            'night', count(*) filter (where l.part = 'night')::int,
            'days', count(distinct l.day)::int,
            'weekend_days', count(distinct l.day) filter (where extract(isodow from l.day) >= 6)::int
          )
          from logged l
        )
      end
      from me m
    ),
    -- For the owner: others don't get pace and time of day.
    'dates_hidden', (select m.hides_dates and m.mine from me m)
  );
$$;
