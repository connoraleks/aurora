-- Reader portrait: a card the app writes about a reader from what they already logged.
--
-- No setup and nothing new stored. reader_portrait() reads the reader's finished books and
-- their progress log and sends back the numbers; the website and the iPhone app turn them into
-- words (src/domain/reader-portrait.ts, ReaderPortrait.swift) for a panel on the profile and
-- for a share picture:
--   * top genres (the reader's own pick for a copy, else the catalog's best fit, else Graphic
--     novels for a comic: the same rule as "Arrange by Genre");
--   * how they read: paper, ebook, audiobook;
--   * when they read: parts of the day and weekends, from the days they logged progress
--     (imports left out, as everywhere), in the reader's own time zone when the app knows it;
--   * pace: days from start to finish of a typical book, and books finished in the last year;
--   * the usual length of a book;
--   * series: how many they started, kept going with, and read start to finish.
--
-- Who sees it: the same people as the "Reading" panel (app.can_see_reader), nothing across a
-- block. A reader who hides when they read (bookcase_show_dates off) keeps pace and time of
-- day to themselves: others get nulls there, and the owner is told so (dates_hidden).
--
-- The portrait is a new panel on the page ("portrait", after "reading"), so the two lists of
-- panel keys allow it. Apps that don't know the key yet skip it.

alter table public.profile_pages
  drop constraint profile_pages_panel_order,
  drop constraint profile_pages_panels_hidden,
  add constraint profile_pages_panel_order check (
    panel_order <@ array['theme_book', 'top_books', 'favorites', 'prompts', 'reading', 'portrait', 'achievements', 'review', 'shelf', 'bookcase', 'quotes', 'guestbook']::text[]
  ),
  add constraint profile_pages_panels_hidden check (
    panels_hidden <@ array['theme_book', 'top_books', 'favorites', 'prompts', 'reading', 'portrait', 'achievements', 'review', 'shelf', 'bookcase', 'quotes', 'guestbook']::text[]
  );

create function public.reader_portrait(p_user uuid, p_tz text default 'UTC')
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
      p_user = (select auth.uid()) as mine
  ),
  -- Finished books; single comic issues aren't books (app.counts_as_book).
  finished as (
    select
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
      case when ub.own_series_name is null then b.series_count end as series_count
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user
      and ub.status = 'finished'
      and b.comic_kind is distinct from 'issue'
  ),
  genres as (
    select f.genre as slug, count(*)::int as books
    from finished f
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
    from finished f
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
  select case when app.can_see_reader(p_user) then
    jsonb_build_object(
      'books', (select count(*)::int from finished),
      'genres', coalesce((select jsonb_agg(jsonb_build_object('slug', g.slug, 'books', g.books) order by g.books desc, g.slug) from genres g), '[]'::jsonb),
      'genre_books', (select count(*)::int from finished f where f.genre is not null),
      'formats', (
        select jsonb_build_object(
          'physical', count(*) filter (where f.format = 'physical')::int,
          'ebook', count(*) filter (where f.format = 'ebook')::int,
          'audiobook', count(*) filter (where f.format = 'audiobook')::int
        )
        from finished f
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
    )
  end;
$$;

revoke execute on function public.reader_portrait(uuid, text) from public, anon;
grant execute on function public.reader_portrait(uuid, text) to authenticated;
