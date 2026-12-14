-- Audiobook listening counts as pages by the book's length (Connor, 2026-12-14).
--
-- The daily ring, the This week chart, the heatmap and widgets used to count a
-- minute of listening as a page, and only when the audiobook's length was known. A typical
-- audiobook covers about half a page a minute, so listeners filled their rings about twice
-- as fast as readers. Now listening counts as the share of the book heard times the book's
-- page count (the reader's own total_pages, else the book's, else 300): the same unit
-- achievements and the league already use. The share comes from the logged position itself
-- (time, chapter or Audible screenshot), so it needs no audiobook length. Hours listened are
-- still reported apart in `seconds`.
--
-- reading_days gains a listened_pages column (keep in step with dailyActivity() in
-- src/domain/stats.ts; supabase/tests/stats.test.ts compares them), and the "ring_closer"
-- achievement counts ring days the same way.

drop function public.reading_days(text);
drop function app.reading_contributions(text);

create function app.reading_contributions(p_tz text)
returns table (day date, pages double precision, seconds double precision, listened_pages double precision, percent double precision)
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
    listened_pages := case when e.format = 'audiobook' then v_delta / 100 * coalesce(nullif(e.copy_pages, 0), 300) else 0 end;
    percent := v_delta;
    return next;
  end loop;
end;
$$;

create function public.reading_days(p_tz text default 'UTC')
returns table (day date, pages int, seconds int, listened_pages int, percent double precision)
language sql
stable
set search_path = ''
as $$
  select c.day, round(sum(c.pages))::int, round(sum(c.seconds))::int, round(sum(c.listened_pages))::int,
    round(sum(c.percent) * 100) / 100
  from app.reading_contributions(p_tz) c
  group by c.day
  order by c.day;
$$;

revoke execute on function app.reading_contributions(text) from public, anon;
grant execute on function app.reading_contributions(text) to authenticated;
revoke execute on function public.reading_days(text) from public, anon;
grant execute on function public.reading_days(text) to authenticated;

create or replace function app.reading_achievement_values(p_user uuid, p_tz text)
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
      -- What the daily ring counts: pages read, plus listening as the share of the book heard
      -- times its page count (else 300), as reading_days does.
      sum(case when l.format <> 'audiobook' and coalesce(l.known_pages, 0) <> 0 then l.delta / 100 * l.known_pages else 0 end) as ring_pages,
      sum(case when l.format = 'audiobook' then l.delta / 100 * coalesce(nullif(l.known_pages, 0), 300) else 0 end) as ring_listened,
      sum(l.delta) as ring_percent
    from logged l
    group by 1, 2
  ),
  day_pages as (
    select d, sum(pages) as pages,
      case
        when round(sum(ring_pages)) + round(sum(ring_listened)) > 0 then round(sum(ring_pages)) + round(sum(ring_listened))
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
