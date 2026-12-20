-- Reading timer (2026-12-19): time a sitting with a paper book, a Kindle or Audible, then log
-- where you got to with the minutes attached.
--
-- 1. progress_events.minutes: how long the sitting behind a log took (1 to 1,440). Any log
--    can carry it, whatever the format; the timer fills it in and the log form lets a reader
--    type it. Older apps never send it.
-- 2. reading_timers: the timer itself, one per reader, on the account so it runs on the
--    website and the iPhone at once (and survives the app being closed). Elapsed time is
--    worked out from the row: (paused_at or now) - started_at - paused_seconds.
-- 3. Time read per day: reading_days gains `minutes`, the time spent reading and listening.
--    A log's own minutes count when it has them; otherwise listening counts the audiobook
--    time it moved through (as `seconds` does), and reading without a timer counts none.
--    A timed sitting counts even when the place didn't move (a re-read, a book's first log
--    being its finish), so it keeps a streak going. Keep in step with dailyActivity() in
--    src/domain/stats.ts (supabase/tests/stats.test.ts compares them).
-- 4. A yearly hours goal now counts that time (hours read or listened), not only listening.
-- 5. The Today ring can count minutes: user_settings.daily_goal_unit ('pages' or 'minutes')
--    and daily_goal_minutes. daily_goal_pages stays, so older apps keep working.

alter table public.progress_events
  add column minutes smallint,
  add constraint progress_minutes check (minutes is null or minutes between 1 and 1440);

alter table public.user_settings
  add column daily_goal_unit text not null default 'pages',
  add column daily_goal_minutes smallint not null default 30,
  add constraint user_settings_daily_goal_unit check (daily_goal_unit in ('pages', 'minutes')),
  add constraint user_settings_daily_goal_minutes check (daily_goal_minutes between 1 and 1440);

-- ---------------------------------------------------------------------------
-- The timer
-- ---------------------------------------------------------------------------

create table public.reading_timers (
  user_id uuid primary key default auth.uid() references public.profiles (id) on delete cascade,
  user_book_id uuid not null references public.user_books (id) on delete cascade,
  started_at timestamptz not null default now(),
  -- Set while paused.
  paused_at timestamptz,
  -- Time spent paused before the current run.
  paused_seconds int not null default 0,
  constraint reading_timers_paused_seconds check (paused_seconds >= 0),
  constraint reading_timers_paused_at check (paused_at is null or paused_at >= started_at)
);

create index reading_timers_user_book_idx on public.reading_timers (user_book_id);

alter table public.reading_timers enable row level security;

-- Your own timer only. Changes go through the functions below, which check the book is yours.
create policy reading_timers_select_own on public.reading_timers for select to authenticated
  using (user_id = (select auth.uid()));
create policy reading_timers_delete_own on public.reading_timers for delete to authenticated
  using (user_id = (select auth.uid()));

grant select, delete on public.reading_timers to authenticated;
grant all on public.reading_timers to service_role;

-- Starts timing a book in your library, replacing any timer already running.
create function public.start_reading_timer(p_user_book uuid)
returns public.reading_timers
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.reading_timers;
begin
  if (select auth.uid()) is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if not exists (select 1 from public.user_books ub where ub.id = p_user_book and ub.user_id = (select auth.uid())) then
    raise exception 'not your library entry' using errcode = '42501';
  end if;
  insert into public.reading_timers (user_id, user_book_id, started_at, paused_at, paused_seconds)
  values ((select auth.uid()), p_user_book, now(), null, 0)
  on conflict (user_id) do update
    set user_book_id = excluded.user_book_id, started_at = excluded.started_at, paused_at = null, paused_seconds = 0
  returning * into v_row;
  return v_row;
end;
$$;

-- Pauses your timer (nothing happens if it's already paused). Returns it, or null with no timer.
create function public.pause_reading_timer()
returns public.reading_timers
language sql
security definer
set search_path = ''
as $$
  update public.reading_timers t
  set paused_at = coalesce(t.paused_at, greatest(now(), t.started_at))
  where t.user_id = (select auth.uid())
  returning t.*;
$$;

-- Starts a paused timer again: the pause is added to paused_seconds.
create function public.resume_reading_timer()
returns public.reading_timers
language sql
security definer
set search_path = ''
as $$
  update public.reading_timers t
  set paused_seconds = t.paused_seconds
        + case when t.paused_at is null then 0 else greatest(0, floor(extract(epoch from now() - t.paused_at)))::int end,
      paused_at = null
  where t.user_id = (select auth.uid())
  returning t.*;
$$;

revoke all on function public.start_reading_timer(uuid) from public, anon;
revoke all on function public.pause_reading_timer() from public, anon;
revoke all on function public.resume_reading_timer() from public, anon;
grant execute on function public.start_reading_timer(uuid) to authenticated;
grant execute on function public.pause_reading_timer() to authenticated;
grant execute on function public.resume_reading_timer() to authenticated;

-- ---------------------------------------------------------------------------
-- Time read per day
-- ---------------------------------------------------------------------------

-- The return type gains `minutes`, so the function is made again (callers below too).
drop function public.reading_days(text);
drop function app.reading_contributions(text);
drop function app.reader_contributions(uuid, text);

create function app.reader_contributions(p_user uuid, p_tz text)
returns table (
  day date,
  pages double precision,
  seconds double precision,
  listened_pages double precision,
  percent double precision,
  minutes double precision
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
    select pe.user_book_id, pe.format, pe.percent::double precision as p, pe.source, pe.created_at, pe.minutes as timed,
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

create function app.reading_contributions(p_tz text)
returns table (
  day date,
  pages double precision,
  seconds double precision,
  listened_pages double precision,
  percent double precision,
  minutes double precision
)
language sql
stable
set search_path = ''
as $$
  select c.day, c.pages, c.seconds, c.listened_pages, c.percent, c.minutes
  from app.reader_contributions((select auth.uid()), p_tz) c;
$$;

revoke execute on function app.reading_contributions(text) from public, anon;
grant execute on function app.reading_contributions(text) to authenticated;

create function public.reading_days(p_tz text default 'UTC')
returns table (day date, pages int, seconds int, listened_pages int, percent double precision, minutes int)
language sql
stable
set search_path = ''
as $$
  select c.day, round(sum(c.pages))::int, round(sum(c.seconds))::int, round(sum(c.listened_pages))::int,
    round(sum(c.percent) * 100) / 100, round(sum(c.minutes))::int
  from app.reading_contributions(p_tz) c
  group by c.day
  order by c.day;
$$;

revoke execute on function public.reading_days(text) from public, anon;
grant execute on function public.reading_days(text) to authenticated;

-- Hours goals count time read or listened (as reading_days' minutes), whole hours rounded down.
create or replace function app.reader_goals(p_user uuid, p_tz text)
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
      round(sum(c.minutes))::int as minutes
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
      else (select coalesce(sum(d.minutes), 0) / 60 from days d where extract(year from d.day) = g.year)
    end)::int
  from goals g;
$$;
