-- Achievements, phase A: personal milestones, range and hidden achievements, a trophy case.
--
-- Fair to every format. Achievements never count minutes listened or pages turned in one
-- format. Anything measured in pages uses "pages read": the share of the book you moved
-- through times its page count (your copy's, else the catalog's, else 300), so a chapter of
-- audiobook, paper or in-app reading earns the same.
--
-- Imported history (Goodreads, StoryGraph, Hardcover) counts for lifetime totals (books
-- finished, pages read, range achievements) but not for streaks, rings, weeks or anything
-- tied to when you read, matching the club leaderboard.
--
-- The catalog (keys, thresholds) lives here so the website and the iPhone app agree; the
-- apps only hold names, descriptions and artwork. Achievements are awarded by
-- sync_achievements(), which the apps call with the reader's time zone, and shown to the
-- same people who can see the reader's shelf.

-- ---------------------------------------------------------------------------
-- Catalog
-- ---------------------------------------------------------------------------

create table public.achievements (
  key text primary key,
  category text not null,
  position int not null,
  -- Value needed for each level, ascending. Yearly achievements have one level a year instead.
  thresholds int[] not null default '{1}',
  yearly boolean not null default false,
  -- Hidden achievements aren't listed until earned.
  hidden boolean not null default false,
  constraint achievements_category check (category in ('milestones', 'range', 'hidden')),
  constraint achievements_key_format check (key ~ '^[a-z_]{1,40}$'),
  constraint achievements_thresholds check (cardinality(thresholds) between 1 and 8)
);

alter table public.achievements enable row level security;
create policy achievements_select on public.achievements for select to authenticated using (true);
grant select on public.achievements to authenticated;
grant all on public.achievements to service_role;

insert into public.achievements (key, category, position, thresholds, yearly, hidden) values
  ('bookworm',          'milestones', 10, '{1,10,50,100,250}',       false, false),
  ('page_turner',       'milestones', 20, '{1000,10000,50000,100000}', false, false),
  ('on_a_roll',         'milestones', 30, '{7,30,100,365}',          false, false),
  ('ring_closer',       'milestones', 40, '{10,50,150,365}',         false, false),
  ('regular',           'milestones', 50, '{4,12,26,52}',            false, false),
  ('goal_getter',       'milestones', 60, '{1}',                     true,  false),
  ('overachiever',      'milestones', 70, '{1}',                     true,  false),
  ('every_which_way',   'range',      10, '{3}',                     false, false),
  ('read_and_listen',   'range',      20, '{1}',                     false, false),
  ('doorstopper',       'range',      30, '{1}',                     false, false),
  ('quick_read',        'range',      40, '{1}',                     false, false),
  ('time_traveller',    'range',      50, '{1}',                     false, false),
  ('series_finisher',   'range',      60, '{1}',                     false, false),
  ('back_for_more',     'range',      70, '{1}',                     false, false),
  ('critic',            'range',      80, '{1,10,50}',               false, false),
  ('night_owl',         'hidden',     10, '{1}',                     false, true),
  ('early_bird',        'hidden',     20, '{1}',                     false, true),
  ('weekend_binge',     'hidden',     30, '{200}',                   false, true),
  ('comeback',          'hidden',     40, '{1}',                     false, true),
  ('know_when_to_fold', 'hidden',     50, '{1}',                     false, true),
  ('new_year',          'hidden',     60, '{1}',                     false, true);

-- ---------------------------------------------------------------------------
-- Earned achievements
-- ---------------------------------------------------------------------------

create table public.user_achievements (
  user_id uuid not null references public.profiles (id) on delete cascade,
  key text not null references public.achievements (key) on delete cascade,
  -- Level reached (1 = first threshold), or the year for yearly achievements.
  level int not null,
  earned_at timestamptz not null default now(),
  -- Set once the reader has seen the unlock; drives the unlock animation.
  seen_at timestamptz,
  -- Earned before achievements existed (first sync), shown as one summary, not one by one.
  backfilled boolean not null default false,
  primary key (user_id, key, level)
);

create index user_achievements_unseen_idx on public.user_achievements (user_id) where seen_at is null;

alter table public.user_achievements enable row level security;

-- Visible to whoever may see your shelf. Written only by sync_achievements().
create policy user_achievements_select on public.user_achievements for select to authenticated
  using (app.can_see_reader(user_id));

grant select on public.user_achievements to authenticated;
grant all on public.user_achievements to service_role;

-- Up to three achievements to show first on your profile.
alter table public.user_settings
  add column pinned_achievements text[] not null default '{}',
  add constraint user_settings_pinned_achievements check (cardinality(pinned_achievements) <= 3);

-- Who has synced at least once, so the first sync counts as the backfill.
create table app.achievement_syncs (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  first_synced_at timestamptz not null default now(),
  last_synced_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Values: one number per achievement (an array of years for yearly ones)
-- ---------------------------------------------------------------------------

create function app.achievement_values(p_user uuid, p_tz text)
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
      b.series_position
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
      (select count(*) from finished f where extract(year from f.finished_on) = g.year) as done
    from public.reading_goals g
    where g.user_id = p_user
  ),
  daily_goal as (
    select coalesce((select s.daily_goal_pages from public.user_settings s where s.user_id = p_user), 20) as pages
  )
  select jsonb_build_object(
    'bookworm', (select count(*) from finished),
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

-- Levels a value has reached: thresholds met, or the years listed for yearly achievements.
create function app.achievement_levels(p_achievement public.achievements, p_value jsonb)
returns int[]
language sql
immutable
set search_path = ''
as $$
  select case
    when p_achievement.yearly then
      coalesce((select array_agg(y::int order by y::int) from jsonb_array_elements_text(p_value) y), '{}')
    else
      coalesce(
        (
          select array_agg(i order by i)
          from generate_subscripts(p_achievement.thresholds, 1) i
          where (p_value #>> '{}')::numeric >= p_achievement.thresholds[i]
        ),
        '{}'
      )
  end;
$$;

-- ---------------------------------------------------------------------------
-- Award: the apps call this with the reader's time zone after loading Home, a profile,
-- or logging progress. Returns everything the reader hasn't seen yet.
-- ---------------------------------------------------------------------------

create function public.sync_achievements(p_tz text default 'UTC')
returns table (key text, level int, earned_at timestamptz, backfilled boolean)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_user uuid := auth.uid();
  v_first boolean;
  v_values jsonb;
begin
  if v_user is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_tz is null or not exists (select 1 from pg_catalog.pg_timezone_names where name = p_tz) then
    p_tz := 'UTC';
  end if;

  v_first := not exists (select 1 from app.achievement_syncs s where s.user_id = v_user);
  insert into app.achievement_syncs (user_id) values (v_user)
  on conflict (user_id) do update set last_synced_at = now();

  v_values := app.achievement_values(v_user, p_tz);

  insert into public.user_achievements (user_id, key, level, backfilled)
  select v_user, a.key, lvl, v_first
  from public.achievements a,
    unnest(app.achievement_levels(a, v_values -> a.key)) lvl
  on conflict do nothing;

  return query
    select ua.key, ua.level, ua.earned_at, ua.backfilled
    from public.user_achievements ua
    join public.achievements a on a.key = ua.key
    where ua.user_id = v_user and ua.seen_at is null
    order by ua.earned_at, a.category, a.position, ua.level;
end;
$$;

revoke execute on function public.sync_achievements(text) from public, anon;
grant execute on function public.sync_achievements(text) to authenticated;

create function public.mark_achievements_seen()
returns void
language sql
security definer
set search_path = ''
as $$
  update public.user_achievements set seen_at = now()
  where user_id = auth.uid() and seen_at is null;
$$;

revoke execute on function public.mark_achievements_seen() from public, anon;
grant execute on function public.mark_achievements_seen() to authenticated;

-- ---------------------------------------------------------------------------
-- Trophy case: every achievement with its progress for one reader. Nothing for someone
-- whose reading you can't see; hidden ones only once earned.
-- ---------------------------------------------------------------------------

create function public.achievement_board(p_user uuid, p_tz text default 'UTC')
returns table (
  key text,
  category text,
  "position" int,
  thresholds int[],
  yearly boolean,
  hidden boolean,
  -- Current value: a count, or the number of years for yearly achievements.
  value numeric,
  -- Levels reached (years for yearly achievements).
  levels int[],
  -- When the highest level was earned; null if reached since the reader last synced.
  earned_at timestamptz,
  pinned boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_values jsonb;
  v_pinned text[];
begin
  if auth.uid() is null or not app.can_see_reader(p_user) then
    return;
  end if;
  if p_tz is null or not exists (select 1 from pg_catalog.pg_timezone_names where name = p_tz) then
    p_tz := 'UTC';
  end if;
  v_values := app.achievement_values(p_user, p_tz);
  v_pinned := coalesce((select s.pinned_achievements from public.user_settings s where s.user_id = p_user), '{}');

  return query
    with lv as (
      select a.*,
        -- Levels from the live values, plus any already awarded (values can fall, e.g. a
        -- book taken off the shelf; earned achievements stay).
        (
          select coalesce(array_agg(distinct x order by x), '{}')
          from unnest(
            app.achievement_levels(a, v_values -> a.key)
            || coalesce((select array_agg(ua.level) from public.user_achievements ua where ua.user_id = p_user and ua.key = a.key), '{}')
          ) x
        ) as reached
      from public.achievements a
    )
    select lv.key, lv.category, lv.position, lv.thresholds, lv.yearly, lv.hidden,
      case when lv.yearly then jsonb_array_length(coalesce(v_values -> lv.key, '[]'))::numeric
           else coalesce((v_values ->> lv.key)::numeric, 0) end,
      lv.reached,
      (
        select max(ua.earned_at) from public.user_achievements ua
        where ua.user_id = p_user and ua.key = lv.key and ua.level = lv.reached[cardinality(lv.reached)]
      ),
      lv.key = any (v_pinned)
    from lv
    where not lv.hidden or cardinality(lv.reached) > 0
    order by lv.category, lv.position;
end;
$$;

revoke execute on function public.achievement_board(uuid, text) from public, anon;
grant execute on function public.achievement_board(uuid, text) to authenticated;

-- Pin up to three of your earned achievements to the front of your trophy case.
create function public.set_pinned_achievements(p_keys text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_keys text[] := coalesce((select array_agg(distinct k) from unnest(p_keys) k where k is not null), '{}');
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if cardinality(v_keys) > 3 then
    raise exception 'pin up to three achievements' using errcode = '22023';
  end if;
  if exists (
    select 1 from unnest(v_keys) k
    where not exists (select 1 from public.user_achievements ua where ua.user_id = auth.uid() and ua.key = k)
  ) then
    raise exception 'you can only pin achievements you''ve earned' using errcode = '22023';
  end if;
  insert into public.user_settings (user_id, pinned_achievements) values (auth.uid(), v_keys)
  on conflict (user_id) do update set pinned_achievements = excluded.pinned_achievements;
end;
$$;

revoke execute on function public.set_pinned_achievements(text[]) from public, anon;
grant execute on function public.set_pinned_achievements(text[]) to authenticated;
