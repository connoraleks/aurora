-- Speed up "whose reading can I see" checks.
--
-- The select policies on reading tables called app.can_see_reader(user_id) for every row.
-- That function runs four lookups (block, privacy setting, friendship, shared club) and,
-- being security definer, is never inlined, so a query over other readers' progress paid
-- ~0.1 ms per row: 3.2 s for a 20-row friend activity feed over 27k events, measured on a
-- seeded copy of the schema. Even the reader's own rows paid ~7 us each.
--
-- app.visible_readers() works out the set of readers once per statement. Postgres runs
-- `user_id in (select ...)` as a hashed subplan, so each row costs one hash lookup.
-- The answer is unchanged: candidates are everyone can_see_reader could ever allow (the
-- reader, friends, clubmates and readers who share with everyone), and each candidate
-- still goes through app.can_see_reader, so blocks and privacy settings apply as before.

create function app.visible_readers()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  with candidates as (
    select auth.uid() as id
    union
    select case when f.requester_id = auth.uid() then f.addressee_id else f.requester_id end
    from public.friendships f
    where f.status = 'accepted' and auth.uid() in (f.requester_id, f.addressee_id)
    union
    select m2.user_id
    from public.club_memberships m1
    join public.club_memberships m2 on m2.club_id = m1.club_id
    where m1.user_id = auth.uid()
    union
    select s.user_id from public.user_settings s where s.shelf_visibility = 'everyone'
  )
  select c.id from candidates c where c.id is not null and app.can_see_reader(c.id);
$$;

revoke execute on function app.visible_readers() from public, anon;
grant execute on function app.visible_readers() to authenticated;

-- Finds the reader's own events, newest first, without reading the whole table.
-- Stats (Home, Stats, /api/v1/stats) page through exactly this order.
create index progress_events_user_created_idx on public.progress_events (user_id, created_at desc, id desc);

drop policy user_books_select on public.user_books;
create policy user_books_select on public.user_books for select to authenticated
  using (user_id in (select app.visible_readers()));

drop policy progress_select on public.progress_events;
create policy progress_select on public.progress_events for select to authenticated
  using (user_id in (select app.visible_readers()));

drop policy reading_goals_select on public.reading_goals;
create policy reading_goals_select on public.reading_goals for select to authenticated
  using (user_id in (select app.visible_readers()));

drop policy collections_select on public.collections;
create policy collections_select on public.collections for select to authenticated
  using (user_id in (select app.visible_readers()));

-- Same result as before. The streak step looked up each member's latest day with a
-- correlated subquery per day row (quadratic in days logged); window functions do it in
-- one pass. 0.5 s -> a few ms for a 10-member club on the seeded data.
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
        and extract(year from ub.finished_on) = extract(year from t.d)
    ),
    coalesce(s.streak, 0)
  from members m
  left join streaks s on s.user_id = m.user_id
  left join week w on w.user_id = m.user_id;
$$;
