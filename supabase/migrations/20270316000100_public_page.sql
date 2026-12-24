-- A page friends can open without an account. The library card (the picture people share) has
-- the address of its reader's page on it, and that address asked everyone for a sign-in.
--
-- Off until the reader switches it on (user_settings.public_page), and off while their shelf
-- is set to "Only me", whatever the switch says. public.public_page() is the only way in: it
-- answers with one small set of facts and never a private book, a date, a review, a status
-- line or anything a friend wrote. A page that is off, a name nobody has and (when signed in)
-- a block all get the same answer, null, so the address never says which.

alter table public.user_settings
  add column public_page boolean not null default false;

comment on column public.user_settings.public_page is
  'Anyone with the address can open a small version of this reader''s page, signed in or not (public.public_page).';

-- ---------------------------------------------------------------------------
-- The reader portrait, for the public page too
-- ---------------------------------------------------------------------------

-- The numbers behind a portrait, moved out of public.reader_portrait word for word so both
-- pages count the same way. It checks nothing: callers decide who may ask. p_mine is the
-- reader looking at their own (private books' genres, and hidden dates, are for them only).
create function app.reader_portrait_json(p_user uuid, p_tz text, p_mine boolean)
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

revoke execute on function app.reader_portrait_json(uuid, text, boolean) from public, anon, authenticated;

create or replace function public.reader_portrait(p_user uuid, p_tz text default 'UTC')
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when app.can_see_reader(p_user)
    then app.reader_portrait_json(p_user, p_tz, p_user = (select auth.uid()))
  end;
$$;

-- ---------------------------------------------------------------------------
-- The public page
-- ---------------------------------------------------------------------------

-- Whether this reader's public page is on. "Only me" wins over the switch.
create function app.has_public_page(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select s.public_page and s.shelf_visibility <> 'only_me'
    from public.user_settings s
    where s.user_id = p_user
  ), false);
$$;

revoke execute on function app.has_public_page(uuid) from public, anon, authenticated;

create function public.public_page(p_username text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_person public.profiles;
  v_page public.profile_pages;
  v_portrait jsonb;
  -- Kept to themselves on their shelf too: the latest books would say when they were read.
  v_hides_dates boolean;
  -- Most readers keep nothing private: then there is nothing to check book by book.
  v_private boolean;
begin
  select * into v_person from public.profiles where username = lower(p_username);
  if v_person.id is null or not app.has_public_page(v_person.id) then
    return null;
  end if;
  if v_me is not null and app.is_blocked_pair(v_me, v_person.id) then
    return null;
  end if;
  select * into v_page from public.profile_pages where user_id = v_person.id;
  v_portrait := app.reader_portrait_json(v_person.id, 'UTC', false);
  v_hides_dates := not coalesce((select s.bookcase_show_dates from public.user_settings s where s.user_id = v_person.id), true);
  v_private := exists (select 1 from public.user_books ub where ub.user_id = v_person.id and ub.private);
  return jsonb_build_object(
    'username', v_person.username,
    'name', v_person.display_name,
    'avatar_url', v_person.avatar_url,
    'bookplate', v_person.bookplate,
    'since', extract(year from v_person.created_at at time zone 'UTC')::int,
    -- Finished books, private ones counted but never named, as everywhere else.
    'books', (v_portrait ->> 'books')::int,
    -- Only what the headline ("Night-owl fantasy reader") is made from.
    'portrait', jsonb_build_object(
      'books', v_portrait -> 'books',
      'genres', v_portrait -> 'genres',
      'genre_books', v_portrait -> 'genre_books',
      'hours', v_portrait -> 'hours'
    ),
    'theme', jsonb_build_object(
      'backdrop', coalesce(v_page.backdrop, 'glow'),
      'accent', coalesce(v_page.accent, 'cream'),
      'font', coalesce(v_page.heading_font, 'serif'),
      'accent_color', v_page.accent_color,
      'backdrop_color', v_page.backdrop_color,
      'card_style', coalesce(v_page.card_style, 'match'),
      'card_color', v_page.card_color
    ),
    -- The "Book cover" backdrop is drawn from this book. Its note stays on the full page.
    'theme_book', case when v_page.theme_book_id is not null and not app.keeps_private(v_person.id, v_page.theme_book_id)
      then app.profile_book_json(v_person.id, v_page.theme_book_id)
    end,
    'top_books', coalesce((
      select jsonb_agg(app.profile_book_json(v_person.id, t.book_id) order by t.position)
      from public.top_books t
      where t.user_id = v_person.id and not app.keeps_private(v_person.id, t.book_id)
    ), '[]'::jsonb),
    'reading', coalesce((
      select jsonb_agg(app.profile_book_json(v_person.id, r.book_id) || jsonb_build_object('percent', floor(r.progress_percent)::int) order by r.library_position, r.updated_at desc)
      from (
        select ub.book_id, ub.progress_percent, ub.library_position, ub.updated_at
        from public.user_books ub
        where ub.user_id = v_person.id and ub.status = 'reading' and not (v_private and app.keeps_private(v_person.id, ub.book_id))
        order by ub.library_position, ub.updated_at desc
        limit 3
      ) r
    ), '[]'::jsonb),
    'dates_hidden', v_hides_dates,
    -- Latest finishes with their stars. Dates hidden: the best rated instead, in no order of time.
    'finished', coalesce((
      select jsonb_agg(app.profile_book_json(v_person.id, f.book_id) || jsonb_build_object('rating', f.rating) order by f.n)
      from (
        select ub.book_id, ub.rating, row_number() over (
          order by
            case when not v_hides_dates then ub.finished_on end desc nulls last,
            ub.rating desc nulls last,
            b.title
        ) as n
        from public.user_books ub
        join public.books b on b.id = ub.book_id
        where ub.user_id = v_person.id
          and ub.status = 'finished'
          and b.comic_kind is distinct from 'issue'
          and not (v_private and app.keeps_private(v_person.id, ub.book_id))
        order by n
        limit 8
      ) f
    ), '[]'::jsonb)
  );
end;
$$;

revoke execute on function public.public_page(text) from public;
grant execute on function public.public_page(text) to anon, authenticated;
