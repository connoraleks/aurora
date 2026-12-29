-- Finish times and reading speed (2026-12-28).
--
-- Two numbers about how fast a book was read:
--
--   Days to finish: first day to last day, the same for every format, so it's what friends and
--   clubs compare. Only for the same book, and only reads the app saw happen (app.finish_days).
--   Pages an hour: from time actually measured (the iPhone reader, player and Listening), timed or
--   typed minutes, or an estimate from the speed an Audible screenshot shows. The reader's own only.
--
-- 1. The clock starts when a book moves to Reading now, not at the first log, and a re-read starts
--    a new one. The day is the reader's own (their stored time zone), so an evening counts as today.
-- 2. progress_events.measured: write only. Friends can read a reader's log, so what an app sends
--    here is moved to reading_measures, which only its reader can see, and never stays on the log.
-- 3. finish_times, club_finish_times, my_reading_speeds, my_quickest_reads: what the screens show.

-- 1. When a read starts -----------------------------------------------------------------------

/** The day it was for the reader, by the time zone their app last told us (else UTC). */
create function app.reader_day(p_user uuid, p_at timestamptz)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select (p_at at time zone app.valid_tz((select s.time_zone from public.user_settings s where s.user_id = p_user)))::date;
$$;

create function app.user_books_start_clock()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_today date;
begin
  -- Finished on a day before the clock started: a read from before the app knew of it.
  if new.finished_on < new.started_on and tg_op = 'UPDATE' and new.started_on is not distinct from old.started_on then
    new.started_on := null;
  end if;
  if new.status <> 'reading' then
    return new;
  end if;
  if tg_op = 'INSERT' then
    -- An import says when it was started, or nobody knows: its first log is then the start.
    if new.started_on is null and new.finished_on is null and new.import_id is null and new.source not in ('goodreads', 'storygraph', 'hardcover') then
      new.started_on := app.reader_day(new.user_id, now());
    end if;
    return new;
  end if;
  -- A start date set in the same change has the last word.
  if old.status = 'reading' or new.started_on is distinct from old.started_on then
    return new;
  end if;

  v_today := app.reader_day(new.user_id, now());
  if (old.status = 'want_to_read' and old.progress_percent = 0)
     -- Read again. A finish taken back within the week is a slip (user_books_left_read), and so is
     -- a log near the end; a log at the very start is a new read whenever it comes.
     or (old.status = 'finished' and (
       new.progress_percent <= 10
       or (new.progress_percent not between 25 and 99.99 and coalesce(old.finished_on, '-infinity') <= v_today - 7)
     )) then
    new.started_on := v_today;
    new.finished_on := null;
  else
    new.started_on := coalesce(new.started_on, v_today);
  end if;
  return new;
end;
$$;

create trigger user_books_start_clock before insert or update of status, finished_on on public.user_books
  for each row execute function app.user_books_start_clock();

-- The same as before (20261210000100), but on the reader's own day, and never before the start.
create or replace function app.user_books_finished()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'finished' and (tg_op = 'INSERT' or old.status is distinct from 'finished') then
    new.finished_on := coalesce(new.finished_on, greatest(new.started_on, app.reader_day(new.user_id, now())));
    new.progress_percent := 100;
  end if;
  return new;
end;
$$;

-- The same as before (20270406000100), but on the reader's own day.
create or replace function app.progress_events_apply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_day date := app.reader_day(new.user_id, new.created_at);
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
      started_on = coalesce(ub.started_on, v_day),
      finished_on = case
        when new.percent >= 100 then coalesce(ub.finished_on, greatest(ub.started_on, v_day))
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

-- 2. Time measured while reading ----------------------------------------------------------------

/**
 * What a log's app measured: `percent` of the book read in `seconds`, by ordinary page turns or
 * playing (jumps, skips and pauses left out), and the audio's `speed` when it's known. An Audible
 * screenshot has only the speed. Gone with its log.
 */
create table public.reading_measures (
  event_id bigint primary key references public.progress_events (id) on delete cascade deferrable initially deferred,
  user_id uuid not null references public.profiles (id) on delete cascade,
  listening boolean not null,
  percent numeric(6, 3),
  seconds int,
  speed numeric(3, 2),
  constraint reading_measures_percent check (percent > 0 and percent <= 100),
  constraint reading_measures_seconds check (seconds between 1 and 86400),
  constraint reading_measures_speed check (speed between 0.5 and 3.5),
  constraint reading_measures_something check ((percent is null) = (seconds is null) and coalesce(percent, speed) is not null)
);

create index reading_measures_user_idx on public.reading_measures (user_id);

alter table public.reading_measures enable row level security;

create policy reading_measures_select_own on public.reading_measures for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.reading_measures from anon, authenticated;
grant select on public.reading_measures to authenticated;
grant all on public.reading_measures to service_role;

-- {"percent": 1.25, "seconds": 840, "speed": 2, "listening": true}
alter table public.progress_events add column measured jsonb;

create function app.progress_events_measured()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v jsonb := new.measured;
begin
  new.measured := null;
  -- A measure that makes no sense is left out; the reader's place still saves.
  begin
    insert into public.reading_measures (event_id, user_id, listening, percent, seconds, speed)
    values (
      new.id, new.user_id,
      coalesce((v ->> 'listening')::boolean, new.format = 'audiobook' or new.read_along),
      (v ->> 'percent')::numeric, (v ->> 'seconds')::int, (v ->> 'speed')::numeric
    );
  exception when data_exception or integrity_constraint_violation then
    null;
  end;
  return new;
end;
$$;

-- After progress_events_fill (by name), which sets whose log it is.
create trigger progress_events_measured before insert on public.progress_events
  for each row when (new.measured is not null) execute function app.progress_events_measured();

-- Checked after the trigger above, so nothing private can be left where friends read.
alter table public.progress_events add constraint progress_measured_moved check (measured is null);

-- 3. Days to finish -----------------------------------------------------------------------------

/**
 * Days from the first to the last, counting both, for a read the app saw happen: null unless it
 * saw the start, the finish and a log in between. Imports, and books marked finished in one go,
 * have dates to show but nothing to compare.
 */
create function app.finish_days(p_copy uuid)
returns int
language sql
stable
security definer
set search_path = ''
as $$
  with copy as (
    select ub.id, ub.user_id, ub.started_on, ub.finished_on
    from public.user_books ub
    where ub.id = p_copy and ub.status = 'finished'
      and ub.started_on is not null and ub.finished_on >= ub.started_on
      -- On the shelf by its first day (a day's slack for dates kept in UTC).
      and app.reader_day(ub.user_id, ub.created_at) <= ub.started_on + 1
      and app.counts_as_book(ub.book_id)
  ),
  logs as (
    select e.percent, e.created_at, e.id, app.reader_day(c.user_id, e.created_at) as day,
      app.is_live_log(e.source, e.created_at, e.recorded_at) as live,
      e.source in ('goodreads', 'storygraph', 'hardcover') as imported
    from copy c
    join public.progress_events e on e.user_book_id = c.id
    where e.created_at >= c.started_on - interval '2 days'
  ),
  finish as (
    select max(l.created_at) as at from copy c, logs l
    where l.live and l.percent >= 100 and abs(l.day - c.finished_on) <= 1
  ),
  along as (
    select l.percent, l.day from copy c, logs l, finish f
    where l.live and l.percent > 0 and l.percent < 100 and l.day >= c.started_on - 1 and l.created_at < f.at
    order by l.created_at, l.id limit 1
  )
  select c.finished_on - c.started_on + 1
  from copy c, along a
  -- A first log well into the book on day one: it was started before the app knew.
  where (a.percent <= 25 or a.day > c.started_on)
    and not exists (select 1 from logs l where l.imported and l.day >= c.started_on);
$$;

/** Whether this reader's dates may be shown to the one asking. */
create function app.shows_dates(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user = (select auth.uid())
    or coalesce((select s.bookcase_show_dates from public.user_settings s where s.user_id = p_user), true);
$$;

revoke execute on function app.reader_day(uuid, timestamptz), app.finish_days(uuid), app.shows_dates(uuid) from public, anon, authenticated;

/**
 * You, your friends and your club mates on one book, whatever edition: who finished it, in how
 * many days (ties share a place), then who is reading it now and which day they're on.
 */
create function public.finish_times(p_book uuid)
returns table (
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  format public.reading_format,
  place int,
  days int,
  day int,
  progress_percent numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  with copies as (
    select ub.* from public.user_books ub where ub.user_id = (select auth.uid())
    union all
    select ub.* from app.shared_copies() ub
  ),
  same as (
    select c.*, app.finish_days(c.id) as days
    from copies c
    join public.books b on b.id = c.book_id
    where (c.book_id = p_book or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(p_book))
      and app.shows_dates(c.user_id)
  ),
  people as (
    select distinct on (s.user_id) s.user_id, s.format, s.days, s.progress_percent,
      app.reader_day(s.user_id, now()) - s.started_on + 1 as day
    from same s
    where s.days is not null
       -- Someone who put it down months ago isn't on day 200.
       or (s.status = 'reading' and s.progress_percent > 0 and s.started_on is not null and s.last_active_at > now() - interval '14 days')
    order by s.user_id, s.days is null, s.finished_on desc
  )
  select p.user_id, pr.username, pr.display_name, pr.avatar_url, p.format,
    case when p.days is not null then (rank() over (order by p.days nulls last))::int end,
    p.days,
    case when p.days is null then greatest(p.day, 1) end,
    case when p.days is null then p.progress_percent end
  from people p
  join public.profiles pr on pr.id = p.user_id
  order by p.days nulls last, p.progress_percent desc, pr.display_name
  limit 60;
$$;

/** The same for a club's read, once the club has met about it (or moved it to its past reads). */
create function public.club_finish_times(p_club_book uuid)
returns table (
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  format public.reading_format,
  place int,
  days int
)
language sql
stable
security definer
set search_path = ''
as $$
  with read as (
    select cb.* from public.club_books cb
    where cb.id = p_club_book and app.is_club_member(cb.club_id)
      and (cb.status = 'finished' or exists (
        select 1 from public.meetings m
        where m.club_book_id = cb.id and coalesce(m.ends_at, m.starts_at + interval '2 hours') < now()
      ))
  ),
  copies as (
    select ub.* from public.user_books ub where ub.user_id = (select auth.uid())
    union all
    select ub.* from app.shared_copies() ub
  ),
  people as (
    select distinct on (ub.user_id) ub.user_id, ub.format, app.finish_days(ub.id) as days
    from read r
    join public.club_memberships m on m.club_id = r.club_id
    join copies ub on ub.user_id = m.user_id
    join public.books b on b.id = ub.book_id
    where (ub.book_id = r.book_id or app.book_match_key(b.open_library_id, b.title, b.authors) = app.book_key(r.book_id))
      and app.shows_dates(ub.user_id)
      -- Read with the club, not years before it picked the book.
      and ub.finished_on >= (r.created_at at time zone 'utc')::date - 1
      and app.finish_days(ub.id) is not null
    order by ub.user_id, ub.finished_on desc
  )
  select p.user_id, pr.username, pr.display_name, pr.avatar_url, p.format,
    (rank() over (order by p.days))::int, p.days
  from people p
  join public.profiles pr on pr.id = p.user_id
  order by p.days, pr.display_name;
$$;

-- 4. Your own speed -----------------------------------------------------------------------------

/**
 * Pages read and seconds spent on each of your books (or one of them), by eye and by ear apart.
 * Measured time first, then timed or typed minutes with the place they moved. A listened book with
 * neither, but with a screenshot that showed its speed, is an estimate: `pages` and `seconds` are
 * then the whole book's at that speed. Comics are left out: a page of one isn't a page of the other.
 */
create function public.my_reading_speeds(p_book uuid default null)
returns table (
  book_id uuid,
  title text,
  cover_url text,
  listening boolean,
  pages numeric,
  seconds int,
  speed numeric,
  estimated boolean,
  last_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  with copies as (
    select ub.id, ub.book_id, ub.started_on, ub.user_id, b.title,
      coalesce(ub.total_pages, b.page_count) as pages, coalesce(ub.total_seconds, b.audio_seconds) as audio
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = (select auth.uid()) and (p_book is null or ub.book_id = p_book)
      and b.comic_kind is null and coalesce(ub.total_pages, b.page_count) > 0
  ),
  logs as (
    select c.id as copy, e.id, e.created_at, e.minutes, e.format = 'audiobook' or e.read_along as listening, e.percent,
      -- Minutes on a book's first log are for all of it only when the book was started that day.
      coalesce(
        lag(e.percent) over (partition by c.id order by e.created_at, e.id),
        case when app.reader_day(c.user_id, e.created_at) = c.started_on then 0 end
      ) as before
    from copies c
    join public.progress_events e on e.user_book_id = c.id
    where exists (select 1 from public.progress_events t where t.user_book_id = c.id and t.minutes is not null)
       or exists (select 1 from public.progress_events t join public.reading_measures m on m.event_id = t.id where t.user_book_id = c.id)
  ),
  samples as (
    select l.copy, l.created_at, m.listening, m.percent, m.seconds, m.speed
    from logs l join public.reading_measures m on m.event_id = l.id
    where m.seconds is not null
    union all
    select l.copy, l.created_at, l.listening, l.percent - l.before, l.minutes * 60, null
    from logs l
    where l.minutes is not null and l.percent > l.before
      and not exists (select 1 from public.reading_measures m where m.event_id = l.id and m.seconds is not null)
  ),
  -- Faster than 300 pages an hour or slower than 3 isn't reading: a jump, or a timer left on.
  sums as (
    select c.id as copy, s.listening,
      sum(s.percent) / 100 * c.pages as pages, sum(s.seconds)::int as seconds,
      coalesce(
        sum(s.speed * s.seconds) filter (where s.speed is not null) / sum(s.seconds) filter (where s.speed is not null),
        sum(s.percent) / 100 * c.audio / sum(s.seconds)
      ) as speed,
      max(s.created_at) as last_at
    from copies c join samples s on s.copy = c.id
    where s.seconds < 60 or s.percent / 100 * c.pages / (s.seconds / 3600.0) between 3 and 300
    group by c.id, c.pages, c.audio, s.listening
    having sum(s.seconds) >= 300
  ),
  shown as (
    select distinct on (l.copy) l.copy, m.speed, l.created_at
    from logs l join public.reading_measures m on m.event_id = l.id
    where m.seconds is null and m.speed is not null
    order by l.copy, l.created_at desc, l.id desc
  )
  select c.book_id, c.title, public.cover_for(c.book_id, c.user_id), r.listening, round(r.pages, 1), r.seconds,
    case when r.speed between 0.5 and 3.5 then round(r.speed, 2) end, r.estimated, r.last_at
  from (
    select s.copy, s.listening, s.pages, s.seconds, case when s.listening then s.speed end as speed, false as estimated, s.last_at
    from sums s
    union all
    select w.copy, true, c.pages, (c.audio / w.speed)::int, w.speed, true, w.created_at
    from shown w join copies c on c.id = w.copy
    where c.audio > 0 and not exists (select 1 from sums s where s.copy = w.copy and s.listening)
      and c.pages / (c.audio / w.speed / 3600) between 3 and 300
  ) r
  join copies c on c.id = r.copy
  order by r.last_at desc;
$$;

/** Your quickest finished books, by pages a day so long and short ones compare fairly. */
create function public.my_quickest_reads(p_limit int default 5)
returns table (book_id uuid, title text, cover_url text, pages int, days int)
language sql
stable
security definer
set search_path = ''
as $$
  select r.book_id, r.title, public.cover_for(r.book_id, r.user_id), r.pages, r.days
  from (
    select ub.book_id, ub.user_id, b.title,
      coalesce(ub.total_pages, b.page_count) as pages, app.finish_days(ub.id) as days
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = (select auth.uid()) and ub.status = 'finished' and ub.started_on is not null
      and b.comic_kind is null and coalesce(ub.total_pages, b.page_count) > 0
  ) r
  where r.days is not null
  order by r.pages::numeric / r.days desc, r.title
  limit least(greatest(p_limit, 1), 50);
$$;

revoke execute on function public.finish_times(uuid), public.club_finish_times(uuid), public.my_reading_speeds(uuid), public.my_quickest_reads(int) from public, anon;
grant execute on function public.finish_times(uuid), public.club_finish_times(uuid), public.my_reading_speeds(uuid), public.my_quickest_reads(int) to authenticated;
