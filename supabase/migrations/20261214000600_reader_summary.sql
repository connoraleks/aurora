-- Reading summary for a profile: books finished this year and all time, current streak,
-- and days read in the last week. Shown on your own profile and to people who can see
-- your library (the same rule as the bookcase), so it runs as the caller and returns no
-- row for someone whose reading you can't see.
--
-- Days come from logged progress in the viewer's time zone (p_tz, an IANA name); imported
-- history (Goodreads, StoryGraph, Hardcover) doesn't count, matching the club leaderboard.
create function public.reader_summary(p_user uuid, p_tz text default 'UTC')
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
        and extract(year from ub.finished_on) = extract(year from t.d)
    ),
    (
      select count(*)::int
      from public.user_books ub
      where ub.user_id = p_user and ub.status = 'finished'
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

revoke execute on function public.reader_summary(uuid, text) from public, anon;
grant execute on function public.reader_summary(uuid, text) to authenticated;
