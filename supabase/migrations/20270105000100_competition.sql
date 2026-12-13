-- Achievements, phase C: competition. A weekly friend league (opt in), duels between two
-- friends, and club quests (on for every club).
--
-- One unit for every format: pages read. Each logged update moves your percent through a
-- book; pages read = that change x the book's page count (your copy's, else the catalog's,
-- else 300). Rules that keep it fair without policing friends:
--
-- * At most 400 pages from one book in one day.
-- * Only the furthest point reached counts; going back and forth earns pages once.
-- * Imported history (Goodreads, StoryGraph, Hardcover) never counts.
-- * A finish bonus needs progress logged on at least two days, and single comic issues
--   don't earn it.
-- * A log only counts when it was recorded close to the time it claims (see recorded_at),
--   so nobody can add reading to a week or a duel after the fact.
--
-- Nothing here runs on a schedule. Weeks, duels and quests are settled the next time one of
-- the people involved opens the app (sync_achievements) or looks at the board.

-- ---------------------------------------------------------------------------
-- When a log was really written
-- ---------------------------------------------------------------------------

-- created_at is when the reading happened and can be set by the client (a log for
-- yesterday, an offline session). recorded_at is when the row arrived, set by the server.
alter table public.progress_events add column recorded_at timestamptz;
update public.progress_events set recorded_at = created_at;
alter table public.progress_events
  alter column recorded_at set default now(),
  alter column recorded_at set not null;

create or replace function app.progress_events_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shelf public.user_books%rowtype;
begin
  select * into v_shelf from public.user_books where id = new.user_book_id;
  if not found or v_shelf.user_id <> auth.uid() then
    raise exception 'not your shelf entry' using errcode = '42501';
  end if;
  new.user_id := v_shelf.user_id;
  new.book_id := v_shelf.book_id;
  new.recorded_at := now();
  return new;
end;
$$;

-- Counts for competition: logged by hand or in the app, at most two days after the fact.
create function app.is_live_log(p_source public.reading_source, p_created timestamptz, p_recorded timestamptz)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_source not in ('goodreads', 'storygraph', 'hardcover')
    and p_created >= p_recorded - interval '2 days'
    and p_created <= p_recorded + interval '10 minutes';
$$;

-- Pages read by these readers between two moments: one row per reader, book and local day.
-- Internal: callers decide whose reading may be shown.
create function app.competition_pages(p_users uuid[], p_from timestamptz, p_to timestamptz, p_tz text)
returns table (user_id uuid, user_book_id uuid, book_id uuid, day date, pages numeric, finishes int)
language sql
stable
security definer
set search_path = ''
as $$
  with touched as (
    select distinct e.user_book_id
    from public.progress_events e
    where e.user_id = any (p_users) and e.created_at >= p_from and e.created_at < p_to
  ),
  -- The whole history of those books, so "furthest point reached" is right. A finish starts
  -- a new read-through (seg), counted from where it restarts.
  ev as (
    select e.id, e.user_id, e.user_book_id, e.book_id, e.percent, e.created_at,
      app.is_live_log(e.source, e.created_at, e.recorded_at) as live,
      (e.created_at at time zone p_tz)::date as day,
      count(*) filter (where e.percent >= 100) over (
        partition by e.user_book_id order by e.created_at, e.id
        rows between unbounded preceding and 1 preceding
      ) as seg
    from public.progress_events e
    join touched t on t.user_book_id = e.user_book_id
    where e.created_at < p_to
  ),
  ev2 as (
    select ev.*,
      row_number() over (partition by ev.user_book_id, ev.seg order by ev.created_at, ev.id) as rn,
      max(ev.percent) over (
        partition by ev.user_book_id, ev.seg order by ev.created_at, ev.id
        rows between unbounded preceding and 1 preceding
      ) as prev_high,
      min(ev.day) filter (where ev.live) over (partition by ev.user_book_id, ev.seg) as first_day
    from ev
  ),
  credit as (
    select ev2.*,
      case
        when ev2.rn = 1 and (ev2.seg > 0 or ev2.percent >= 100) then 0
        else greatest(0, ev2.percent - coalesce(ev2.prev_high, 0))
      end as delta
    from ev2
  )
  select c.user_id, c.user_book_id, c.book_id, c.day,
    least(400, sum(c.delta / 100 * coalesce(ub.total_pages, b.page_count, 300)))::numeric,
    (count(*) filter (where c.percent >= 100 and c.first_day < c.day and b.comic_kind is distinct from 'issue'))::int
  from credit c
  join public.user_books ub on ub.id = c.user_book_id
  join public.books b on b.id = c.book_id
  where c.live and c.delta > 0 and c.created_at >= p_from
  group by c.user_id, c.user_book_id, c.book_id, c.day;
$$;

revoke execute on function app.competition_pages(uuid[], timestamptz, timestamptz, text) from public, anon, authenticated;

create function app.valid_tz(p_tz text)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when p_tz is not null and exists (select 1 from pg_catalog.pg_timezone_names where name = p_tz) then p_tz
    else 'UTC'
  end;
$$;

-- ---------------------------------------------------------------------------
-- Weekly friend league (opt in)
-- ---------------------------------------------------------------------------

-- Set while you're in the league. Friends in the league see your pages, days read and
-- finishes for the week, and nothing else.
alter table public.user_settings add column league_joined_at timestamptz;

create function public.set_league_joined(p_joined boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  insert into public.user_settings as s (user_id, league_joined_at)
  values (auth.uid(), case when p_joined then now() end)
  on conflict (user_id) do update
    set league_joined_at = case when p_joined then coalesce(s.league_joined_at, now()) end;
end;
$$;

revoke execute on function public.set_league_joined(boolean) from public, anon;
grant execute on function public.set_league_joined(boolean) to authenticated;

-- Who is on a reader's board for a week ending at p_before: the reader and their friends
-- who had joined by then. A friend whose shelf is private is left out, not shown as zero.
create function app.league_members(p_user uuid, p_before timestamptz)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select s.user_id
  from public.user_settings s
  where s.user_id = p_user and s.league_joined_at < p_before
  union
  select s.user_id
  from public.friendships f
  join public.user_settings s
    on s.user_id = case when f.requester_id = p_user then f.addressee_id else f.requester_id end
  where f.status = 'accepted' and p_user in (f.requester_id, f.addressee_id)
    and s.league_joined_at < p_before
    and s.shelf_visibility <> 'only_me';
$$;

revoke execute on function app.league_members(uuid, timestamptz) from public, anon, authenticated;

-- One reader's board for the week starting on p_week (a Monday) in their time zone.
-- Points are pages read plus 50 for each book finished. Days read is its own ranking, so a
-- steady reader can win something too.
create function app.league_standings(p_user uuid, p_tz text, p_week date)
returns table (user_id uuid, pages int, finishes int, days int, points int, rank int, days_rank int)
language sql
stable
security definer
set search_path = ''
as $$
  with bounds as (
    select (p_week::timestamp at time zone p_tz) as from_at, ((p_week + 7)::timestamp at time zone p_tz) as to_at
  ),
  members as (
    select m as user_id from bounds b, app.league_members(p_user, b.to_at) m
  ),
  scored as (
    select c.user_id, round(sum(c.pages))::int as pages, sum(c.finishes)::int as finishes, count(distinct c.day)::int as days
    from bounds b,
      app.competition_pages((select coalesce(array_agg(m.user_id), '{}') from members m), b.from_at, b.to_at, p_tz) c
    group by c.user_id
  ),
  totals as (
    select m.user_id,
      coalesce(s.pages, 0) as pages,
      coalesce(s.finishes, 0) as finishes,
      coalesce(s.days, 0) as days,
      coalesce(s.pages, 0) + 50 * coalesce(s.finishes, 0) as points
    from members m
    left join scored s on s.user_id = m.user_id
  )
  select t.user_id, t.pages, t.finishes, t.days, t.points,
    (rank() over (order by t.points desc))::int,
    (rank() over (order by t.days desc))::int
  from totals t;
$$;

revoke execute on function app.league_standings(uuid, text, date) from public, anon, authenticated;

-- Your league board: this week (p_weeks_ago = 0) or an earlier one. Nothing until you join.
create function public.friend_league(p_tz text default 'UTC', p_weeks_ago int default 0)
returns table (week_start date, user_id uuid, pages int, finishes int, days int, points int, rank int, days_rank int)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_tz text := app.valid_tz(p_tz);
  v_week date;
begin
  if auth.uid() is null
    or not exists (select 1 from public.user_settings s where s.user_id = auth.uid() and s.league_joined_at is not null) then
    return;
  end if;
  v_week := date_trunc('week', now() at time zone v_tz)::date - 7 * least(greatest(coalesce(p_weeks_ago, 0), 0), 8);
  return query
    select v_week, s.user_id, s.pages, s.finishes, s.days, s.points, s.rank, s.days_rank
    from app.league_standings(auth.uid(), v_tz, v_week) s
    order by s.rank, s.days desc, s.user_id;
end;
$$;

revoke execute on function public.friend_league(text, int) from public, anon;
grant execute on function public.friend_league(text, int) to authenticated;

-- How each finished week ended for you. Written once, when the week is first looked at
-- after it ends, so later changes (a friend leaving, a deleted log) don't rewrite history.
create table public.league_results (
  user_id uuid not null references public.profiles (id) on delete cascade,
  week_start date not null,
  rank int not null,
  days_rank int not null,
  points int not null,
  pages int not null,
  days int not null,
  finishes int not null,
  -- People on your board that week, you included.
  participants int not null,
  created_at timestamptz not null default now(),
  primary key (user_id, week_start)
);

alter table public.league_results enable row level security;
create policy league_results_select_own on public.league_results for select to authenticated
  using (user_id = auth.uid());
grant select on public.league_results to authenticated;
grant all on public.league_results to service_role;

create function app.settle_league(p_user uuid, p_tz text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_joined timestamptz;
  v_this date := date_trunc('week', now() at time zone p_tz)::date;
  v_from date;
  v_week date;
begin
  select s.league_joined_at into v_joined from public.user_settings s where s.user_id = p_user;
  if v_joined is null then
    return;
  end if;
  -- From the week you joined, or the week after the last one settled; at most 8 weeks back.
  v_from := greatest(
    date_trunc('week', v_joined at time zone p_tz)::date,
    v_this - 56,
    coalesce((select max(r.week_start) + 7 from public.league_results r where r.user_id = p_user), '-infinity'::date)
  );
  v_week := v_from;
  while v_week < v_this loop
    insert into public.league_results (user_id, week_start, rank, days_rank, points, pages, days, finishes, participants)
    select p_user, v_week, s.rank, s.days_rank, s.points, s.pages, s.days, s.finishes, s.participants
    from (
      select st.*, count(*) over () as participants from app.league_standings(p_user, p_tz, v_week) st
    ) s
    where s.user_id = p_user
    on conflict do nothing;
    v_week := v_week + 7;
  end loop;
end;
$$;

revoke execute on function app.settle_league(uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Duels: you and one friend, by invitation
-- ---------------------------------------------------------------------------

create table public.duels (
  id uuid primary key default gen_random_uuid(),
  challenger_id uuid not null references public.profiles (id) on delete cascade,
  opponent_id uuid not null references public.profiles (id) on delete cascade,
  -- Most pages read, most days read, or first to finish the same book.
  metric text not null,
  book_id uuid references public.books (id) on delete cascade,
  length_days int,
  status text not null default 'pending',
  -- Each side's time zone, for "days read".
  challenger_tz text not null default 'UTC',
  opponent_tz text not null default 'UTC',
  created_at timestamptz not null default now(),
  -- Set when the invitation is accepted.
  starts_at timestamptz,
  ends_at timestamptz,
  finished_at timestamptz,
  challenger_score numeric,
  opponent_score numeric,
  -- Null on a finished duel means a draw.
  winner_id uuid references public.profiles (id) on delete set null,
  constraint duels_not_self check (challenger_id <> opponent_id),
  constraint duels_metric check (metric in ('pages', 'days', 'finish')),
  constraint duels_status check (status in ('pending', 'active', 'finished', 'declined', 'cancelled', 'expired')),
  constraint duels_shape check (
    (metric = 'finish' and book_id is not null and length_days is null)
    or (metric <> 'finish' and book_id is null and length_days in (7, 14))
  )
);

create index duels_challenger_idx on public.duels (challenger_id, status);
create index duels_opponent_idx on public.duels (opponent_id, status);

alter table public.duels enable row level security;

-- Only the two people in it. Written through the functions below.
create policy duels_select on public.duels for select to authenticated
  using (auth.uid() in (challenger_id, opponent_id) and not app.is_blocked_pair(challenger_id, opponent_id));

grant select on public.duels to authenticated;
grant all on public.duels to service_role;

create function public.create_duel(
  p_opponent uuid,
  p_metric text,
  p_length_days int default null,
  p_book uuid default null,
  p_tz text default 'UTC'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_id uuid;
  v_title text;
begin
  if v_user is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_opponent is null or p_opponent = v_user or not app.are_friends(v_user, p_opponent) then
    raise exception 'you can only challenge a friend' using errcode = '22023';
  end if;
  if p_metric is null or p_metric not in ('pages', 'days', 'finish') then
    raise exception 'pick what the duel is about' using errcode = '22023';
  end if;
  if p_metric = 'finish' then
    select b.title into v_title from public.books b where b.id = p_book;
    if v_title is null then
      raise exception 'pick a book for the duel' using errcode = '22023';
    end if;
    if exists (
      select 1 from public.user_books ub
      where ub.user_id = v_user and ub.book_id = p_book and ub.status = 'finished'
    ) then
      raise exception 'you''ve already finished that book' using errcode = '22023';
    end if;
    p_length_days := null;
  else
    p_book := null;
    if p_length_days is null or p_length_days not in (7, 14) then
      raise exception 'a duel lasts one or two weeks' using errcode = '22023';
    end if;
  end if;
  perform app.settle_duels(v_user);
  if exists (
    select 1 from public.duels d
    where d.status in ('pending', 'active')
      and least(d.challenger_id, d.opponent_id) = least(v_user, p_opponent)
      and greatest(d.challenger_id, d.opponent_id) = greatest(v_user, p_opponent)
  ) then
    raise exception 'you already have a duel going with them' using errcode = '22023';
  end if;
  if (
    select count(*) from public.duels d
    where d.status in ('pending', 'active') and v_user in (d.challenger_id, d.opponent_id)
  ) >= 5 then
    raise exception 'finish one of your duels first (five at a time)' using errcode = '22023';
  end if;

  insert into public.duels (challenger_id, opponent_id, metric, book_id, length_days, challenger_tz)
  values (v_user, p_opponent, p_metric, p_book, p_length_days, app.valid_tz(p_tz))
  returning id into v_id;

  perform app.notify(
    p_opponent, 'duel_challenge', v_user, null, v_id,
    jsonb_build_object('duel_id', v_id, 'metric', p_metric, 'length_days', p_length_days, 'book_id', p_book, 'book_title', v_title)
  );
  return v_id;
end;
$$;

-- Accept or decline an invitation. The clock starts when you accept.
create function public.respond_duel(p_duel uuid, p_accept boolean, p_tz text default 'UTC')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_duel public.duels%rowtype;
  v_title text;
begin
  if v_user is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select * into v_duel from public.duels d where d.id = p_duel and d.opponent_id = v_user for update;
  if not found or v_duel.status <> 'pending' or v_duel.created_at < now() - interval '7 days' then
    raise exception 'that invitation is no longer open' using errcode = '22023';
  end if;
  if not coalesce(p_accept, false) then
    -- Quietly: the challenger isn't told.
    update public.duels set status = 'declined', finished_at = now() where id = p_duel;
    return;
  end if;
  if app.is_blocked_pair(v_duel.challenger_id, v_user) then
    raise exception 'that invitation is no longer open' using errcode = '22023';
  end if;
  if v_duel.metric = 'finish' then
    if exists (
      select 1 from public.user_books ub
      where ub.user_id = v_user and ub.book_id = v_duel.book_id and ub.status = 'finished'
    ) then
      raise exception 'you''ve already finished that book' using errcode = '22023';
    end if;
    select b.title into v_title from public.books b where b.id = v_duel.book_id;
  end if;
  update public.duels
  set status = 'active',
      opponent_tz = app.valid_tz(p_tz),
      starts_at = now(),
      -- A race to finish a book has no set length; it's called a draw after 90 days.
      ends_at = now() + make_interval(days => coalesce(v_duel.length_days, 90))
  where id = p_duel;
  perform app.notify(
    v_duel.challenger_id, 'duel_accepted', v_user, null, p_duel,
    jsonb_build_object('duel_id', p_duel, 'metric', v_duel.metric, 'length_days', v_duel.length_days, 'book_id', v_duel.book_id, 'book_title', v_title)
  );
end;
$$;

-- Take back an invitation nobody has answered, or call off a race to finish a book
-- (those have no end date). One- and two-week duels run their course.
create function public.cancel_duel(p_duel uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_duel public.duels%rowtype;
begin
  if v_user is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  perform app.settle_duels(v_user);
  select * into v_duel from public.duels d
  where d.id = p_duel and v_user in (d.challenger_id, d.opponent_id) for update;
  if not found
    or not (
      (v_duel.status = 'pending' and v_duel.challenger_id = v_user)
      or (v_duel.status = 'active' and v_duel.metric = 'finish')
    ) then
    raise exception 'that duel can''t be called off' using errcode = '22023';
  end if;
  update public.duels set status = 'cancelled', finished_at = now() where id = p_duel;
end;
$$;

-- One side's score so far: pages read, days read, or how far through the book they are.
create function app.duel_score(p_duel public.duels, p_user uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select case p_duel.metric
    when 'finish' then coalesce(
      (
        select case when ub.status = 'finished' then 100 else ub.progress_percent end
        from public.user_books ub
        where ub.user_id = p_user and ub.book_id = p_duel.book_id
      ),
      0
    )
    else (
      select case p_duel.metric when 'pages' then coalesce(round(sum(c.pages)), 0) else count(distinct c.day) end
      from app.competition_pages(
        array[p_user], p_duel.starts_at, least(p_duel.ends_at, now()),
        case when p_user = p_duel.challenger_id then p_duel.challenger_tz else p_duel.opponent_tz end
      ) c
    )
  end;
$$;

revoke execute on function app.duel_score(public.duels, uuid) from public, anon, authenticated;

-- When someone finished the duel's book after it started (a log at 100%).
create function app.duel_finish_time(p_duel public.duels, p_user uuid)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select min(e.created_at)
  from public.progress_events e
  where e.user_id = p_user and e.book_id = p_duel.book_id and e.percent >= 100
    and e.created_at >= p_duel.starts_at and e.created_at < p_duel.ends_at
    and app.is_live_log(e.source, e.created_at, e.recorded_at);
$$;

revoke execute on function app.duel_finish_time(public.duels, uuid) from public, anon, authenticated;

-- Close whatever is due among one person's duels: stale invitations, duels past their end,
-- and races where somebody has finished the book.
create function app.settle_duels(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  d public.duels%rowtype;
  v_c numeric;
  v_o numeric;
  v_ct timestamptz;
  v_ot timestamptz;
  v_winner uuid;
  v_done boolean;
  v_at timestamptz;
  v_title text;
begin
  update public.duels set status = 'expired', finished_at = now()
  where status = 'pending' and p_user in (challenger_id, opponent_id) and created_at < now() - interval '7 days';

  for d in
    select * from public.duels
    where status = 'active' and p_user in (challenger_id, opponent_id)
    for update skip locked
  loop
    v_done := false;
    v_winner := null;
    v_at := d.ends_at;
    if d.metric = 'finish' then
      v_ct := app.duel_finish_time(d, d.challenger_id);
      v_ot := app.duel_finish_time(d, d.opponent_id);
      if v_ct is not null or v_ot is not null then
        v_done := true;
        v_at := least(coalesce(v_ct, 'infinity'), coalesce(v_ot, 'infinity'));
        v_winner := case
          when v_ct is not distinct from v_ot then null
          when v_ot is null or v_ct < v_ot then d.challenger_id
          else d.opponent_id
        end;
      elsif now() >= d.ends_at then
        v_done := true;
      end if;
    elsif now() >= d.ends_at then
      v_done := true;
    end if;
    continue when not v_done;

    v_c := app.duel_score(d, d.challenger_id);
    v_o := app.duel_score(d, d.opponent_id);
    if d.metric <> 'finish' then
      v_winner := case when v_c > v_o then d.challenger_id when v_o > v_c then d.opponent_id end;
    end if;
    update public.duels
    set status = 'finished', finished_at = v_at, challenger_score = v_c, opponent_score = v_o, winner_id = v_winner
    where id = d.id;

    select b.title into v_title from public.books b where b.id = d.book_id;
    perform app.notify(
      d.challenger_id, 'duel_result', d.opponent_id, null, d.id,
      jsonb_build_object('duel_id', d.id, 'metric', d.metric, 'book_title', v_title,
        'result', case when v_winner is null then 'draw' when v_winner = d.challenger_id then 'won' else 'lost' end)
    );
    perform app.notify(
      d.opponent_id, 'duel_result', d.challenger_id, null, d.id,
      jsonb_build_object('duel_id', d.id, 'metric', d.metric, 'book_title', v_title,
        'result', case when v_winner is null then 'draw' when v_winner = d.opponent_id then 'won' else 'lost' end)
    );
  end loop;
end;
$$;

revoke execute on function app.settle_duels(uuid) from public, anon, authenticated;

-- Your duels: invitations, the ones running (with the score so far) and recent results.
create function public.my_duels()
returns table (
  id uuid,
  challenger_id uuid,
  opponent_id uuid,
  metric text,
  book_id uuid,
  length_days int,
  status text,
  created_at timestamptz,
  starts_at timestamptz,
  ends_at timestamptz,
  finished_at timestamptz,
  challenger_score numeric,
  opponent_score numeric,
  winner_id uuid
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    return;
  end if;
  perform app.settle_duels(v_user);
  return query
    select d.id, d.challenger_id, d.opponent_id, d.metric, d.book_id, d.length_days, d.status,
      d.created_at, d.starts_at, d.ends_at, d.finished_at,
      case when d.status = 'active' then app.duel_score(d, d.challenger_id) else d.challenger_score end,
      case when d.status = 'active' then app.duel_score(d, d.opponent_id) else d.opponent_score end,
      d.winner_id
    from public.duels d
    where v_user in (d.challenger_id, d.opponent_id)
      and not app.is_blocked_pair(d.challenger_id, d.opponent_id)
      and (
        d.status in ('pending', 'active')
        or (d.status = 'finished' and d.finished_at > now() - interval '30 days')
      )
    order by
      case d.status when 'pending' then 0 when 'active' then 1 else 2 end,
      coalesce(d.finished_at, d.ends_at, d.created_at) desc
    limit 40;
end;
$$;

revoke execute on function public.create_duel(uuid, text, int, uuid, text) from public, anon;
grant execute on function public.create_duel(uuid, text, int, uuid, text) to authenticated;
revoke execute on function public.respond_duel(uuid, boolean, text) from public, anon;
grant execute on function public.respond_duel(uuid, boolean, text) to authenticated;
revoke execute on function public.cancel_duel(uuid) from public, anon;
grant execute on function public.cancel_duel(uuid) to authenticated;
revoke execute on function public.my_duels() from public, anon;
grant execute on function public.my_duels() to authenticated;

-- ---------------------------------------------------------------------------
-- Club quests: the whole club, working together, automatically
-- ---------------------------------------------------------------------------
--
-- * Pages together: each calendar month (UTC), about 300 pages a member. Done the moment
--   the club's total gets there.
-- * Halfway together: when the current read has a meeting coming up, every member reading
--   it is past 50% when the meeting starts. Needs at least two readers and half the club.
--
-- Members whose shelf is private aren't counted either way. A quest that isn't reached just
-- goes away; nobody is told.

create table public.club_quests (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  kind text not null,
  -- pages: the month it covers. halfway: the read and the meeting it leads up to.
  month date,
  club_book_id uuid references public.club_books (id) on delete cascade,
  meeting_id uuid references public.meetings (id) on delete cascade,
  -- Pages to read together, or the percent everyone needs to pass.
  target int not null,
  -- Pages so far, or readers past the mark.
  progress int not null default 0,
  -- halfway: readers counted.
  participants int not null default 0,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  completed_at timestamptz,
  -- Set when it's over, reached or not.
  settled_at timestamptz,
  checked_at timestamptz,
  created_at timestamptz not null default now(),
  constraint club_quests_kind check (kind in ('pages', 'halfway')),
  constraint club_quests_shape check (
    (kind = 'pages' and month is not null and club_book_id is null and meeting_id is null)
    or (kind = 'halfway' and month is null and club_book_id is not null and meeting_id is not null)
  )
);

create unique index club_quests_month_key on public.club_quests (club_id, month) where kind = 'pages';
create unique index club_quests_meeting_key on public.club_quests (meeting_id) where kind = 'halfway';
create index club_quests_club_idx on public.club_quests (club_id, ends_at desc);

-- Who helped complete a quest (for the Quest party achievement).
create table public.club_quest_members (
  quest_id uuid not null references public.club_quests (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  pages int,
  primary key (quest_id, user_id)
);

create index club_quest_members_user_idx on public.club_quest_members (user_id);

alter table public.club_quests enable row level security;
alter table public.club_quest_members enable row level security;

create policy club_quests_select on public.club_quests for select to authenticated
  using (app.is_club_member(club_id));
create policy club_quest_members_select_own on public.club_quest_members for select to authenticated
  using (user_id = auth.uid());

grant select on public.club_quests, public.club_quest_members to authenticated;
grant all on public.club_quests, public.club_quest_members to service_role;

create function app.quest_members(p_club uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id from public.club_memberships m
  where m.club_id = p_club and app.shelf_visibility(m.user_id) <> 'only_me';
$$;

revoke execute on function app.quest_members(uuid) from public, anon, authenticated;

-- Start the quests a club should have, bring their progress up to date and close the ones
-- that are over. Open quests are re-counted at most once per p_max_age.
create function app.refresh_club_quests(p_club uuid, p_max_age interval default interval '10 minutes')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_members uuid[] := coalesce((select array_agg(m) from app.quest_members(p_club) m), '{}');
  v_count int := cardinality(v_members);
  v_month_start timestamptz := date_trunc('month', now() at time zone 'UTC') at time zone 'UTC';
  v_month_end timestamptz := (date_trunc('month', now() at time zone 'UTC') + interval '1 month') at time zone 'UTC';
  v_from timestamptz;
  v_created timestamptz;
  v_book record;
  q public.club_quests%rowtype;
  v_until timestamptz;
  v_progress int;
  v_participants int;
  v_done boolean;
  v_title text;
begin
  if v_count >= 2 then
    -- This month's pages quest. A club started this month gets a smaller target.
    if not exists (
      select 1 from public.club_quests cq
      where cq.club_id = p_club and cq.kind = 'pages' and cq.month = (v_month_start at time zone 'UTC')::date
    ) then
      select c.created_at into v_created from public.clubs c where c.id = p_club;
      v_from := greatest(v_month_start, date_trunc('day', v_created at time zone 'UTC') at time zone 'UTC');
      insert into public.club_quests (club_id, kind, month, target, starts_at, ends_at)
      values (
        p_club, 'pages', (v_month_start at time zone 'UTC')::date,
        greatest(
          100,
          (round(
            300 * v_count
            * extract(epoch from v_month_end - v_from) / extract(epoch from v_month_end - v_month_start)
            / 50
          ) * 50)::int
        ),
        v_from, v_month_end
      )
      on conflict do nothing;
    end if;

    -- Halfway together, for the current read's next meeting.
    select cb.id as club_book_id, m.id as meeting_id, m.starts_at
    into v_book
    from public.club_books cb
    join public.meetings m on m.club_id = cb.club_id and (m.club_book_id = cb.id or m.club_book_id is null)
    where cb.club_id = p_club and cb.status = 'current' and m.starts_at > now()
    order by m.starts_at
    limit 1;
    if found then
      insert into public.club_quests (club_id, kind, club_book_id, meeting_id, target, starts_at, ends_at)
      values (p_club, 'halfway', v_book.club_book_id, v_book.meeting_id, 50, now(), v_book.starts_at)
      on conflict do nothing;
    end if;
  end if;

  -- A moved meeting moves its quest.
  update public.club_quests cq
  set ends_at = m.starts_at, checked_at = null
  from public.meetings m
  where cq.club_id = p_club and cq.kind = 'halfway' and cq.settled_at is null
    and m.id = cq.meeting_id and m.starts_at <> cq.ends_at and m.starts_at > cq.starts_at;

  for q in
    select * from public.club_quests cq
    where cq.club_id = p_club and cq.settled_at is null
      and (cq.checked_at is null or cq.checked_at < now() - p_max_age or cq.ends_at <= now())
    for update skip locked
  loop
    v_until := least(q.ends_at, now());
    v_done := false;
    if q.kind = 'pages' then
      select coalesce(round(sum(c.pages)), 0)::int into v_progress
      from app.competition_pages(v_members, q.starts_at, v_until, 'UTC') c;
      v_participants := v_count;
      v_done := v_progress >= q.target;
    else
      select count(*)::int, (count(*) filter (where r.passed))::int
      into v_participants, v_progress
      from (
        select
          (ub.status = 'finished' and (ub.finished_on is null or ub.finished_on <= (v_until at time zone 'UTC')::date + 1))
          or exists (
            select 1 from public.progress_events e
            where e.user_book_id = ub.id and e.percent >= q.target and e.created_at <= v_until
              and e.source not in ('goodreads', 'storygraph', 'hardcover')
          ) as passed
        from public.club_books cb
        join public.user_books ub on ub.book_id = cb.book_id and ub.user_id = any (v_members)
        where cb.id = q.club_book_id
      ) r;
      -- Decided when the meeting starts, not before: someone may still pick the book up.
      v_done := now() >= q.ends_at
        and v_participants >= 2 and v_participants * 2 >= v_count and v_progress = v_participants;
    end if;

    update public.club_quests
    set progress = v_progress,
        participants = v_participants,
        checked_at = now(),
        completed_at = case when v_done then v_until end,
        settled_at = case when v_done or now() >= q.ends_at then now() end
    where id = q.id;

    if v_done then
      if q.kind = 'pages' then
        insert into public.club_quest_members (quest_id, user_id, pages)
        select q.id, c.user_id, round(sum(c.pages))::int
        from app.competition_pages(v_members, q.starts_at, v_until, 'UTC') c
        group by c.user_id
        on conflict do nothing;
      else
        insert into public.club_quest_members (quest_id, user_id)
        select q.id, ub.user_id
        from public.club_books cb
        join public.user_books ub on ub.book_id = cb.book_id and ub.user_id = any (v_members)
        where cb.id = q.club_book_id
        on conflict do nothing;
      end if;
      select b.title into v_title
      from public.club_books cb join public.books b on b.id = cb.book_id
      where cb.id = q.club_book_id;
      perform app.notify_club_members(
        p_club, 'club_quest', null, q.id,
        jsonb_build_object('quest_id', q.id, 'quest_kind', q.kind, 'target', q.target, 'month', q.month, 'book_title', v_title)
      );
    end if;
  end loop;
end;
$$;

revoke execute on function app.refresh_club_quests(uuid, interval) from public, anon, authenticated;

-- A club's quests: the ones running, and the ones it completed (its seals), newest first.
create function public.club_quests(p_club uuid)
returns table (
  id uuid,
  kind text,
  month date,
  club_book_id uuid,
  book_title text,
  target int,
  progress int,
  participants int,
  starts_at timestamptz,
  ends_at timestamptz,
  completed_at timestamptz,
  -- Pages you added (pages quests).
  my_pages int,
  -- Whether you were one of the people who got it done.
  helped boolean
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_user uuid := auth.uid();
begin
  if v_user is null or not app.is_club_member(p_club) then
    return;
  end if;
  perform app.refresh_club_quests(p_club, interval '1 minute');
  return query
    select q.id, q.kind, q.month, q.club_book_id,
      (select b.title from public.club_books cb join public.books b on b.id = cb.book_id where cb.id = q.club_book_id),
      q.target, q.progress, q.participants, q.starts_at, q.ends_at, q.completed_at,
      case
        when q.kind <> 'pages' then null
        when q.completed_at is not null then (select qm.pages from public.club_quest_members qm where qm.quest_id = q.id and qm.user_id = v_user)
        when app.shelf_visibility(v_user) = 'only_me' then null
        else (
          select coalesce(round(sum(c.pages)), 0)::int
          from app.competition_pages(array[v_user], q.starts_at, least(q.ends_at, now()), 'UTC') c
        )
      end,
      exists (select 1 from public.club_quest_members qm where qm.quest_id = q.id and qm.user_id = v_user)
    from public.club_quests q
    where q.club_id = p_club and (q.settled_at is null or q.completed_at is not null)
    order by (q.completed_at is not null), q.kind, q.completed_at desc
    limit 30;
end;
$$;

revoke execute on function public.club_quests(uuid) from public, anon;
grant execute on function public.club_quests(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'friend_request', 'friend_accepted',
  'reply', 'discussion',
  'meeting_new', 'meeting_changed', 'meeting_cancelled', 'meeting_reminder',
  'round_nominating', 'round_voting', 'poll', 'club_read', 'member_joined',
  'cheer',
  'report',
  'club_invite',
  'duel_challenge', 'duel_accepted', 'duel_result',
  'club_quest'
));

-- Duels follow the "Friends" settings group; a finished quest is club news.
create or replace function app.notification_category(p_kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_kind = 'reply' then 'replies'
    when p_kind = 'discussion' then 'discussion'
    when p_kind like 'meeting_%' then 'meetings'
    when p_kind in ('friend_request', 'friend_accepted', 'club_invite') or p_kind like 'duel_%' then 'friends'
    when p_kind = 'cheer' then 'cheers'
    else 'clubs'
  end;
$$;

-- Duels live on the Friends screen: they count toward its badge and clear when it's opened.
create or replace function public.mark_notifications_read_for(p_club uuid default null, p_club_book uuid default null, p_friends boolean default false)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_left int;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  update public.notifications set read_at = now()
  where user_id = auth.uid() and read_at is null
    and (
      (p_club_book is not null and data ->> 'club_book_id' = p_club_book::text and kind in ('reply', 'discussion'))
      or (p_club is not null and p_club_book is null and club_id = p_club and kind not in ('reply', 'discussion'))
      or (p_friends and kind in ('friend_request', 'friend_accepted', 'duel_challenge', 'duel_accepted', 'duel_result'))
    );
  select count(*) into v_left from public.notifications where user_id = auth.uid() and read_at is null;
  return v_left;
end;
$$;

create or replace function public.notification_badges()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'unread', count(*),
    'friends', count(*) filter (where kind in ('friend_request', 'friend_accepted', 'duel_challenge', 'duel_accepted', 'duel_result')),
    'clubs', coalesce(
      (
        select jsonb_object_agg(club_id, n)
        from (
          select club_id, count(*) as n from public.notifications
          where user_id = auth.uid() and read_at is null and club_id is not null
          group by club_id
        ) per_club
      ),
      '{}'::jsonb
    )
  )
  from public.notifications
  where user_id = auth.uid() and read_at is null;
$$;

-- ---------------------------------------------------------------------------
-- Achievements: the competition group
-- ---------------------------------------------------------------------------

alter table public.achievements drop constraint achievements_category;
alter table public.achievements
  add constraint achievements_category check (category in ('milestones', 'range', 'social', 'competition', 'hidden'));

insert into public.achievements (key, category, position, thresholds, yearly, hidden) values
  ('pace_setter',     'competition', 10, '{1}',       false, false),
  ('photo_finish',    'competition', 20, '{1}',       false, false),
  ('league_champion', 'competition', 30, '{1,5,20}',  false, false),
  ('duelist',         'competition', 40, '{1,10,25}', false, false),
  ('good_sport',      'competition', 50, '{5}',       false, false),
  ('quest_party',     'competition', 60, '{1,5,12}',  false, false);

create function app.competition_achievement_values(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with losses as (
    select d.finished_at, row_number() over (order by d.finished_at, d.id) as n
    from public.duels d
    where d.status = 'finished' and d.winner_id is not null and d.winner_id <> p_user
      and p_user in (d.challenger_id, d.opponent_id)
  )
  select jsonb_build_object(
    -- Furthest along in a club read when its meeting started (the first to get there, if
    -- several had finished), with at least one other member reading.
    'pace_setter', (
      select count(*)
      from public.meetings m
      join public.club_books cb on cb.id = m.club_book_id
      join public.club_memberships me on me.club_id = m.club_id and me.user_id = p_user
      cross join lateral (
        select s.user_id, count(*) over () as readers
        from (
          select e.user_id, max(e.percent) as top
          from public.progress_events e
          join public.club_memberships cm on cm.club_id = m.club_id and cm.user_id = e.user_id
          where e.book_id = cb.book_id and e.created_at <= m.starts_at
            and app.is_live_log(e.source, e.created_at, e.recorded_at)
          group by e.user_id
        ) s
        cross join lateral (
          select min(e2.created_at) as reached
          from public.progress_events e2
          where e2.user_id = s.user_id and e2.book_id = cb.book_id and e2.percent >= s.top
            and e2.created_at <= m.starts_at
            and app.is_live_log(e2.source, e2.created_at, e2.recorded_at)
        ) r
        where s.top > 0
        order by s.top desc, r.reached, s.user_id
        limit 1
      ) lead
      where m.starts_at <= now() and lead.user_id = p_user and lead.readers >= 2
    ),
    -- Finished a club read within an hour of another member.
    'photo_finish', (
      select count(distinct cb.id)
      from public.club_books cb
      join public.club_memberships me on me.club_id = cb.club_id and me.user_id = p_user
      join public.progress_events mine
        on mine.user_id = p_user and mine.book_id = cb.book_id and mine.percent >= 100
        and app.is_live_log(mine.source, mine.created_at, mine.recorded_at)
      join public.progress_events theirs
        on theirs.book_id = cb.book_id and theirs.user_id <> p_user and theirs.percent >= 100
        and theirs.created_at between mine.created_at - interval '1 hour' and mine.created_at + interval '1 hour'
        and app.is_live_log(theirs.source, theirs.created_at, theirs.recorded_at)
      join public.club_memberships cm on cm.club_id = cb.club_id and cm.user_id = theirs.user_id
    ),
    -- Weeks you topped your league, with someone to beat and something read.
    'league_champion', (
      select count(*) from public.league_results r
      where r.user_id = p_user and r.rank = 1 and r.points > 0 and r.participants >= 2
    ),
    'duelist', (select count(*) from public.duels d where d.status = 'finished' and d.winner_id = p_user),
    -- Five duels lost, and a new challenge sent after the fifth.
    'good_sport', (
      select least((select count(*) from losses), 4)
        + case
            when exists (
              select 1 from losses l
              join public.duels c on c.challenger_id = p_user and c.created_at > l.finished_at
              where l.n = 5
            ) then 1
            else 0
          end
    ),
    'quest_party', (
      select count(*) from public.club_quest_members qm
      join public.club_quests q on q.id = qm.quest_id
      where qm.user_id = p_user and q.completed_at is not null
    )
  );
$$;

create or replace function app.achievement_values(p_user uuid, p_tz text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.reading_achievement_values(p_user, p_tz)
    || app.social_achievement_values(p_user)
    || app.competition_achievement_values(p_user);
$$;

-- Settle what's due for one reader: finished league weeks, duels, and their clubs' quests.
create function app.settle_competition(p_user uuid, p_tz text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_club uuid;
begin
  perform app.settle_league(p_user, p_tz);
  perform app.settle_duels(p_user);
  for v_club in select m.club_id from public.club_memberships m where m.user_id = p_user loop
    perform app.refresh_club_quests(v_club);
  end loop;
end;
$$;

revoke execute on function app.settle_competition(uuid, text) from public, anon, authenticated;

-- As before, and settles the league, duels and quests first so their achievements land.
create or replace function public.sync_achievements(p_tz text default 'UTC')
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
  p_tz := app.valid_tz(p_tz);

  v_first := not exists (select 1 from app.achievement_syncs s where s.user_id = v_user);
  insert into app.achievement_syncs (user_id) values (v_user)
  on conflict (user_id) do update set last_synced_at = now();

  perform app.settle_competition(v_user, p_tz);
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
