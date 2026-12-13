-- Comics and graphic novels.
--
-- A comic is a normal book with a kind: a single issue, a collected edition (trade
-- paperback, hardcover, omnibus), a graphic novel or a manga volume. Issues carry their
-- number as text ("1", "0", "1.5", "Annual 1") beside the numeric series_position used
-- for sorting, and the Metron ids they were found under (https://metron.cloud).
--
-- Single issues don't count toward the yearly book goal, the profile's books count, the
-- club leaderboard or the Bookworm/goal achievements: a 22-page issue isn't a book. Their
-- pages still count everywhere, and the stats page shows issues as their own number.

create type public.comic_kind as enum ('issue', 'collected', 'graphic_novel', 'manga');

alter table public.books
  add column comic_kind public.comic_kind,
  add column issue_number text,
  add column metron_id text,
  add column metron_series_id text,
  add constraint books_issue_number_length check (issue_number is null or char_length(issue_number) between 1 and 20),
  add constraint books_metron_id_format check (metron_id is null or metron_id ~ '^[0-9]{1,12}$'),
  add constraint books_metron_series_id_format check (metron_series_id is null or metron_series_id ~ '^[0-9]{1,12}$');

create unique index books_metron_key on public.books (metron_id) where metron_id is not null;
create index books_metron_series_idx on public.books (metron_series_id) where metron_series_id is not null;

-- Whether a finished copy of this book counts as a book (everything but single issues).
create function app.counts_as_book(p_book uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select b.comic_kind is distinct from 'issue' from public.books b where b.id = p_book), true);
$$;

revoke execute on function app.counts_as_book(uuid) from public, anon;
grant execute on function app.counts_as_book(uuid) to authenticated;

-- Add a comic found on Metron (or a comic edition with an ISBN) without duplicates:
-- matches on Metron id, then ISBN, fills in only what the existing row is missing.
create function public.upsert_comic(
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
  v_number text := nullif(trim(p_issue_number), '');
  v_series text := nullif(trim(p_series_name), '');
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_title is null or char_length(trim(p_title)) = 0 then
    raise exception 'title is required' using errcode = '22023';
  end if;

  select id into v_id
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

revoke execute on function public.upsert_comic(text, public.comic_kind, text, text, text, text, numeric, int, text[], text, int, int, text) from public, anon;
grant execute on function public.upsert_comic(text, public.comic_kind, text, text, text, text, numeric, int, text[], text, int, int, text) to authenticated;

-- Say what kind of comic a book is (or that it isn't one), for books found by ISBN that
-- the catalog didn't recognise. Anyone with the book on their shelf can set it while it's
-- unset; after that only whoever added the book can change it.
create function public.set_book_comic_kind(p_book uuid, p_kind public.comic_kind)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.user_books ub where ub.book_id = p_book and ub.user_id = auth.uid()) then
    raise exception 'add the book to your library first' using errcode = '42501';
  end if;
  update public.books b
  set comic_kind = p_kind
  where b.id = p_book
    and b.metron_id is null
    and (b.comic_kind is null or b.created_by = auth.uid());
  if not found then
    raise exception 'someone already set what kind of book this is' using errcode = '42501';
  end if;
end;
$$;

revoke execute on function public.set_book_comic_kind(uuid, public.comic_kind) from public, anon;
grant execute on function public.set_book_comic_kind(uuid, public.comic_kind) to authenticated;

-- Catching up on a run: mark several issues read at once (books already finished are left
-- alone). Like any past read, no reading time or streak days; a date counts toward that day.
create function public.mark_books_read(p_books uuid[], p_finished_on date default null)
returns int
language plpgsql
set search_path = ''
as $$
declare
  v_book uuid;
  v_shelf uuid;
  v_status public.shelf_status;
  v_done int := 0;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if coalesce(array_length(p_books, 1), 0) > 500 then
    raise exception 'too many at once' using errcode = '22023';
  end if;
  foreach v_book in array coalesce(p_books, '{}') loop
    select ub.id, ub.status into v_shelf, v_status
    from public.user_books ub where ub.user_id = auth.uid() and ub.book_id = v_book;
    if v_shelf is null then
      insert into public.user_books (book_id, status, total_pages)
      select b.id, 'want_to_read', b.page_count from public.books b where b.id = v_book
      returning id, status into v_shelf, v_status;
    end if;
    if v_shelf is not null and v_status <> 'finished' then
      perform public.finish_book_earlier(v_shelf, p_finished_on);
      v_done := v_done + 1;
    end if;
    v_shelf := null;
  end loop;
  return v_done;
end;
$$;

revoke execute on function public.mark_books_read(uuid[], date) from public, anon;
grant execute on function public.mark_books_read(uuid[], date) to authenticated;

-- The counts below are the same functions as before, now leaving single issues out.
create or replace function public.reader_summary(p_user uuid, p_tz text default 'UTC')
returns table (books_this_year int, books_all_time int, streak int, days_this_week int)
language sql
stable
set search_path = ''
as $$
  with today as (
    select (now() at time zone p_tz)::date as d
  ),
  days as (
    select distinct (e.created_at at time zone p_tz)::date as d
    from public.progress_events e
    where e.user_id = p_user
      and e.source not in ('goodreads', 'storygraph', 'hardcover')
      and e.created_at > now() - interval '400 days'
  ),
  runs as (
    -- Consecutive days share the same anchor (gaps and islands).
    select d.d, d.d + (row_number() over (order by d.d desc))::int as anchor
    from days d
  ),
  latest as (
    select r.anchor, r.d from runs r order by r.d desc limit 1
  )
  select
    (
      select count(*)::int
      from public.user_books ub, today t
      where ub.user_id = p_user
        and ub.status = 'finished'
        and ub.finished_on is not null
        and app.counts_as_book(ub.book_id)
        and extract(year from ub.finished_on) = extract(year from t.d)
    ),
    (
      select count(*)::int
      from public.user_books ub
      where ub.user_id = p_user and ub.status = 'finished' and app.counts_as_book(ub.book_id)
    ),
    coalesce(
      (
        select case when l.d >= t.d - 1 then (select count(*)::int from runs r where r.anchor = l.anchor) else 0 end
        from latest l, today t
      ),
      0
    ),
    (select count(*)::int from days d, today t where d.d > t.d - 7)
  where app.can_see_reader(p_user);
$$;

create or replace function public.club_leaderboard(p_club uuid, p_tz text default 'UTC')
returns table (user_id uuid, days_this_week int, books_this_year int, streak int)
language sql
stable
set search_path = ''
as $$
  with members as (
    select m.user_id from public.club_memberships m
    where m.club_id = p_club
      -- Members whose reading you can't see are left out rather than shown as zeros.
      and m.user_id in (select app.visible_readers())
  ),
  today as (
    select (now() at time zone p_tz)::date as d
  ),
  days as (
    select distinct e.user_id, (e.created_at at time zone p_tz)::date as d
    from public.progress_events e
    join members using (user_id)
    where e.source not in ('goodreads', 'storygraph', 'hardcover')
      and e.created_at > now() - interval '400 days'
  ),
  runs as (
    -- Consecutive days share the same anchor (gaps and islands).
    select d.user_id, d.d,
      d.d + (row_number() over (partition by d.user_id order by d.d desc))::int as anchor,
      max(d.d) over (partition by d.user_id) as last_d
    from days d
  ),
  streaks as (
    -- The latest day has row_number 1, so its run's anchor is last_d + 1.
    select r.user_id,
      case
        when max(r.last_d) >= (select t.d from today t) - 1 then (count(*) filter (where r.anchor = r.last_d + 1))::int
        else 0
      end as streak
    from runs r
    group by r.user_id
  ),
  week as (
    select d.user_id, count(*)::int as n
    from days d, today t
    where d.d > t.d - 7
    group by d.user_id
  )
  select
    m.user_id,
    coalesce(w.n, 0),
    (
      select count(*)::int
      from public.user_books ub, today t
      where ub.user_id = m.user_id
        and ub.status = 'finished'
        and ub.finished_on is not null
        and app.counts_as_book(ub.book_id)
        and extract(year from ub.finished_on) = extract(year from t.d)
    ),
    coalesce(s.streak, 0)
  from members m
  left join streaks s on s.user_id = m.user_id
  left join week w on w.user_id = m.user_id;
$$;

create or replace function app.achievement_values(p_user uuid, p_tz text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with shelf as (
    select ub.*,
      coalesce(ub.total_pages, b.page_count) as known_pages,
      coalesce(ub.total_pages, b.page_count, 300) as pages,
      b.published_year,
      b.series_slug,
      b.series_count,
      b.series_position,
      b.comic_kind
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user
  ),
  finished as (
    select * from shelf where status = 'finished'
  ),
  -- Each event's credit, as in the stats page: progress past the furthest point reached,
  -- where a finish starts a new read-through (a re-read) counted from where it restarts.
  ev as (
    select e.id, e.user_book_id, e.format, e.percent, e.source, e.created_at,
      (e.created_at at time zone p_tz) as local_at,
      count(*) filter (where e.percent >= 100) over (
        partition by e.user_book_id order by e.created_at, e.id
        rows between unbounded preceding and 1 preceding
      ) as seg
    from public.progress_events e
    where e.user_id = p_user
  ),
  ev2 as (
    select ev.*,
      row_number() over (partition by ev.user_book_id, ev.seg order by ev.created_at, ev.id) as rn,
      max(ev.percent) over (
        partition by ev.user_book_id, ev.seg order by ev.created_at, ev.id
        rows between unbounded preceding and 1 preceding
      ) as prev_high
    from ev
  ),
  credit as (
    select ev2.*,
      case
        when ev2.rn = 1 and (ev2.seg > 0 or ev2.percent >= 100) then 0
        else greatest(0, ev2.percent - coalesce(ev2.prev_high, 0))
      end as delta,
      ev2.source in ('goodreads', 'storygraph', 'hardcover') as imported
    from ev2
  ),
  logged as (
    select c.*, s.pages, s.known_pages, s.total_seconds, s.format as copy_format
    from credit c
    join shelf s on s.id = c.user_book_id
    where not c.imported
  ),
  -- Pages read per day, at most 400 from one book in a day.
  book_days as (
    select l.user_book_id, l.local_at::date as d,
      least(400, sum(l.delta / 100 * l.pages)) as pages,
      -- What the daily ring counts (a listened minute is a page).
      sum(case when l.format <> 'audiobook' and l.known_pages is not null then l.delta / 100 * l.known_pages else 0 end) as ring_pages,
      sum(case when l.format = 'audiobook' and l.total_seconds is not null then l.delta / 100 * l.total_seconds else 0 end) as ring_seconds,
      sum(l.delta) as ring_percent
    from logged l
    group by 1, 2
  ),
  day_pages as (
    select d, sum(pages) as pages,
      case
        when round(sum(ring_pages)) + round(sum(ring_seconds)) / 60 > 0 then round(sum(ring_pages)) + round(sum(ring_seconds)) / 60
        else sum(ring_percent)
      end as effort
    from book_days
    group by d
  ),
  -- Days with any logged progress (as the profile streak counts them).
  active as (
    select distinct l.local_at::date as d from logged l
  ),
  runs as (
    select a.d, a.d - (row_number() over (order by a.d))::int as anchor from active a
  ),
  gaps as (
    select a.d - lag(a.d) over (order by a.d) as gap from active a
  ),
  goals as (
    select g.year, g.books,
      (select count(*) from finished f where extract(year from f.finished_on) = g.year and f.comic_kind is distinct from 'issue') as done
    from public.reading_goals g
    where g.user_id = p_user
  ),
  daily_goal as (
    select coalesce((select s.daily_goal_pages from public.user_settings s where s.user_id = p_user), 20) as pages
  )
  select jsonb_build_object(
    'bookworm', (select count(*) from finished f where f.comic_kind is distinct from 'issue'),
    'page_turner', (
      select coalesce(round(sum(
        case when s.status = 'finished' then 100 else s.progress_percent end / 100 * s.pages
      )), 0)
      from shelf s
      where s.status <> 'want_to_read'
    ),
    'on_a_roll', (select coalesce(max(n), 0) from (select count(*) as n from runs group by anchor) x),
    'ring_closer', (select count(*) from day_pages, daily_goal g where round(effort) >= g.pages),
    'regular', (
      select count(*) from (
        select date_trunc('week', d) from active group by 1 having count(*) >= 5
      ) w
    ),
    'goal_getter', (select coalesce(jsonb_agg(year order by year), '[]') from goals where done >= books),
    'overachiever', (select coalesce(jsonb_agg(year order by year), '[]') from goals where done >= ceil(books * 1.5)),
    'every_which_way', (
      select count(distinct fmt) from (
        select f.format as fmt from finished f where f.format is not null
        union
        select l.format from logged l join finished f on f.id = l.user_book_id
      ) x
    ),
    'read_and_listen', (
      select count(*) from (
        select l.user_book_id from logged l
        group by 1
        having bool_or(l.format = 'audiobook') and bool_or(l.format <> 'audiobook')
      ) x
    ),
    'doorstopper', (select count(*) from finished where known_pages >= 600),
    'quick_read', (select count(*) from finished where known_pages < 150),
    'time_traveller', (select count(*) from finished where published_year < 1900),
    'series_finisher', (
      select count(*) from (
        select f.series_slug from finished f
        where f.series_slug is not null and f.series_count is not null
          and f.series_position >= 1 and f.series_position = floor(f.series_position)
        group by f.series_slug
        having count(distinct f.series_position) >= max(f.series_count)
      ) x
    ),
    'back_for_more', (select count(*) from credit c where c.seg > 0 and c.rn > 1 and c.percent >= 100),
    'critic', (select count(*) from shelf where review is not null),
    'night_owl', (select count(*) from logged where extract(hour from local_at) < 4),
    'early_bird', (select count(*) from logged where extract(hour from local_at) between 4 and 5),
    'weekend_binge', (
      select coalesce(round(max(sat.pages + coalesce(sun.pages, 0))), 0)
      from (
        select d, pages from day_pages where extract(isodow from d) = 6
        union all
        -- A Sunday without its Saturday.
        select d - 1, 0 from day_pages where extract(isodow from d) = 7
      ) sat
      left join day_pages sun on sun.d = sat.d + 1
    ),
    'comeback', (select count(*) from gaps where gap > 30),
    'know_when_to_fold', (select count(*) from shelf where status = 'did_not_finish'),
    'new_year', (select count(*) from active where extract(month from d) = 1 and extract(day from d) = 1)
  );
$$;
