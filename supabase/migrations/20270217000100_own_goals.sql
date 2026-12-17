-- Your own goals.
--
-- Until now the yearly goal counted books and the week ring closed at five reading days.
-- A reader can now set the year's goal in books, pages or hours listened, and choose how many
-- reading days a week close their week ring (1 to 7).
--
-- Storage. A books goal stays in reading_goals, untouched, so app versions already on phones
-- keep reading and writing it. A pages or hours goal lives in reading_measure_goals. A reader
-- has one goal a year: saving one kind removes the other (triggers below), so an older app sees
-- "no goal" for a pages goal and, when it sets a books goal, replaces it.
--
-- What counts. Books: books finished that year, single comic issues aside (as before).
-- Pages: pages read plus listening counted as pages, as the daily ring counts them, added up
-- over the year's days. Hours: whole hours listened. Imports never count toward pages or hours.
-- Progress is never stored: app.reader_goals() works it out, the "Goal getter" and
-- "Overachiever" stamps use it, and public.reader_goal() hands it to the apps for anyone the
-- viewer may see (app.can_see_reader).
--
-- The "Regular" stamp still means five reading days in a week, whatever the ring is set to,
-- so a lower target can't be used to earn it.

alter table public.user_settings
  add column week_days_goal smallint not null default 5,
  add constraint user_settings_week_days_goal check (week_days_goal between 1 and 7);

create table public.reading_measure_goals (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  year int not null,
  unit text not null,
  target int not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, year),
  constraint reading_measure_goals_year check (year between 2000 and 2100),
  constraint reading_measure_goals_unit check (unit in ('pages', 'hours')),
  constraint reading_measure_goals_target check (target between 1 and case unit when 'pages' then 500000 else 5000 end)
);

create trigger reading_measure_goals_touch before update on public.reading_measure_goals
  for each row execute function app.touch_updated_at();

alter table public.reading_measure_goals enable row level security;

-- Seen by the same people as a books goal: yourself first, then whoever may see your reading.
create policy reading_measure_goals_select on public.reading_measure_goals for select to authenticated
  using (user_id = (select auth.uid()) or user_id in (select app.visible_readers()));
create policy reading_measure_goals_insert_own on public.reading_measure_goals for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy reading_measure_goals_update_own on public.reading_measure_goals for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy reading_measure_goals_delete_own on public.reading_measure_goals for delete to authenticated
  using (user_id = (select auth.uid()));

grant select, insert, update, delete on public.reading_measure_goals to authenticated;
grant all on public.reading_measure_goals to service_role;

-- One goal a year: saving a books goal removes that year's pages or hours goal, and the
-- other way around. Runs as the reader, whose own rows the delete policies allow.
create function app.one_yearly_goal()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_table_name = 'reading_goals' then
    delete from public.reading_measure_goals where user_id = new.user_id and year = new.year;
  else
    delete from public.reading_goals where user_id = new.user_id and year = new.year;
  end if;
  return new;
end;
$$;

create trigger reading_goals_one_goal after insert or update on public.reading_goals
  for each row execute function app.one_yearly_goal();
create trigger reading_measure_goals_one_goal after insert or update on public.reading_measure_goals
  for each row execute function app.one_yearly_goal();

-- What a reader read each day, event by event: app.reading_contributions() for any reader.
-- It runs with the caller's rights, so row level security still decides whose events it sees;
-- the functions below that run as the owner call it for a reader they have checked.
create function app.reader_contributions(p_user uuid, p_tz text)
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
    where pe.user_id = p_user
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

revoke execute on function app.reader_contributions(uuid, text) from public, anon;
grant execute on function app.reader_contributions(uuid, text) to authenticated;

-- The caller's own days, as before, now through the function above.
create or replace function app.reading_contributions(p_tz text)
returns table (day date, pages double precision, seconds double precision, listened_pages double precision, percent double precision)
language sql
stable
set search_path = ''
as $$
  select c.day, c.pages, c.seconds, c.listened_pages, c.percent
  from app.reader_contributions((select auth.uid()), p_tz) c;
$$;

-- Every yearly goal a reader has set, with how far along it is in the goal's own unit.
-- Days are rounded as reading_days rounds them, so the year adds up to what the stats show.
create function app.reader_goals(p_user uuid, p_tz text)
returns table (year int, unit text, target int, done int)
language sql
stable
security definer
set search_path = ''
as $$
  with goals as (
    select g.year, 'books'::text as unit, g.books as target
    from public.reading_goals g
    where g.user_id = p_user
    union all
    select m.year, m.unit, m.target
    from public.reading_measure_goals m
    where m.user_id = p_user
  ),
  -- Only worked out when there is a pages or hours goal to measure.
  days as materialized (
    select c.day,
      round(sum(c.pages))::int + round(sum(c.listened_pages))::int as pages,
      round(sum(c.seconds))::int as seconds
    from app.reader_contributions(p_user, p_tz) c
    where exists (select 1 from goals g where g.unit <> 'books')
    group by c.day
  )
  select g.year, g.unit, g.target,
    (case g.unit
      when 'books' then (
        select count(*)
        from public.user_books ub
        join public.books b on b.id = ub.book_id
        where ub.user_id = p_user and ub.status = 'finished'
          and extract(year from ub.finished_on) = g.year
          and b.comic_kind is distinct from 'issue'
      )
      when 'pages' then (select coalesce(sum(d.pages), 0) from days d where extract(year from d.day) = g.year)
      -- Whole hours, rounded down, so 99 h 59 m is not yet 100 hours.
      else (select coalesce(sum(d.seconds), 0) / 3600 from days d where extract(year from d.day) = g.year)
    end)::int
  from goals g;
$$;

revoke execute on function app.reader_goals(uuid, text) from public, anon;

-- One year's goal for a reader the viewer may see: no row when there is no goal that year or
-- their reading is hidden from the viewer.
create function public.reader_goal(p_user uuid, p_year int, p_tz text default 'UTC')
returns table (unit text, target int, done int)
language sql
stable
security definer
set search_path = ''
as $$
  select g.unit, g.target, g.done
  from app.reader_goals(p_user, p_tz) g
  where g.year = p_year and app.can_see_reader(p_user);
$$;

revoke execute on function public.reader_goal(uuid, int, text) from public, anon;
grant execute on function public.reader_goal(uuid, int, text) to authenticated;

-- Sets the caller's goal for a year in one step; a null target removes it. Runs as the
-- caller, so the policies and checks above apply.
create function public.set_reading_goal(p_year int, p_unit text, p_target int)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if p_target is null then
    delete from public.reading_goals where user_id = auth.uid() and year = p_year;
    delete from public.reading_measure_goals where user_id = auth.uid() and year = p_year;
  elsif p_unit = 'books' then
    insert into public.reading_goals (user_id, year, books)
    values (auth.uid(), p_year, p_target)
    on conflict (user_id, year) do update set books = excluded.books;
  elsif p_unit in ('pages', 'hours') then
    insert into public.reading_measure_goals (user_id, year, unit, target)
    values (auth.uid(), p_year, p_unit, p_target)
    on conflict (user_id, year) do update set unit = excluded.unit, target = excluded.target;
  else
    raise exception 'unknown goal unit: %', p_unit using errcode = '22023';
  end if;
end;
$$;

revoke execute on function public.set_reading_goal(int, text, int) from public, anon;
grant execute on function public.set_reading_goal(int, text, int) to authenticated;

-- The stamps: "Goal getter" and "Overachiever" now measure the goal in its own unit. The rest
-- of the function is as it was in 20270111000100_listened_pages.sql.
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
  -- The yearly goal in its own unit (books, pages or hours), as public.reader_goal reports it.
  goals as (
    select g.year, g.target, g.done from app.reader_goals(p_user, p_tz) g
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
    'goal_getter', (select coalesce(jsonb_agg(year order by year), '[]') from goals where done >= target),
    'overachiever', (select coalesce(jsonb_agg(year order by year), '[]') from goals where done >= ceil(target * 1.5)),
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
