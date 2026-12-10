-- Club race line and leaderboard.
--
-- Both run as the caller (security invoker), so row-level security decides whose shelf and
-- progress show up: a member who keeps their reading private, or someone across a block,
-- simply isn't in the results. Positions only, never anything from the book.

-- Everyone's place in a club read, with where they were a week ago (for "passed you").
create function public.club_race(p_club_book uuid)
returns table (
  user_id uuid,
  progress_percent numeric,
  status public.shelf_status,
  format public.reading_format,
  week_ago_percent numeric,
  updated_at timestamptz
)
language sql
stable
set search_path = ''
as $$
  select
    ub.user_id,
    ub.progress_percent,
    ub.status,
    ub.format,
    coalesce(
      (
        select e.percent
        from public.progress_events e
        where e.user_book_id = ub.id and e.created_at <= now() - interval '7 days'
        order by e.created_at desc, e.id desc
        limit 1
      ),
      0
    ),
    ub.updated_at
  from public.club_books cb
  join public.club_memberships m on m.club_id = cb.club_id
  join public.user_books ub on ub.book_id = cb.book_id and ub.user_id = m.user_id
  where cb.id = p_club_book;
$$;

revoke execute on function public.club_race(uuid) from public, anon;
grant execute on function public.club_race(uuid) to authenticated;

-- Per member: days read in the last 7, books finished this year, and current streak.
-- Days come from logged progress in the reader's time zone (p_tz, an IANA name), and
-- imported history (Goodreads, StoryGraph, Hardcover) doesn't count.
create function public.club_leaderboard(p_club uuid, p_tz text default 'UTC')
returns table (user_id uuid, days_this_week int, books_this_year int, streak int)
language sql
stable
set search_path = ''
as $$
  with members as (
    select m.user_id from public.club_memberships m where m.club_id = p_club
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
    select d.user_id, d.d, d.d + (row_number() over (partition by d.user_id order by d.d desc))::int as anchor
    from days d
  ),
  latest as (
    select r.user_id, r.anchor
    from runs r
    where r.d = (select max(x.d) from days x where x.user_id = r.user_id)
  ),
  streaks as (
    select l.user_id,
      case
        when max(r.d) >= (select t.d from today t) - 1 then count(*)::int
        else 0
      end as streak
    from latest l
    join runs r on r.user_id = l.user_id and r.anchor = l.anchor
    group by l.user_id
  )
  select
    m.user_id,
    (select count(*)::int from days d, today t where d.user_id = m.user_id and d.d > t.d - 7),
    (
      select count(*)::int
      from public.user_books ub, today t
      where ub.user_id = m.user_id
        and ub.status = 'finished'
        and ub.finished_on is not null
        and extract(year from ub.finished_on) = extract(year from t.d)
    ),
    coalesce(s.streak, 0)
  from members m
  left join streaks s on s.user_id = m.user_id
  -- Members whose reading you can't see are left out rather than shown as zeros.
  where app.can_see_reader(m.user_id);
$$;

revoke execute on function public.club_leaderboard(uuid, text) from public, anon;
grant execute on function public.club_leaderboard(uuid, text) to authenticated;
