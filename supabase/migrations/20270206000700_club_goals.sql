-- Club reading goals: a whole club aims at one number for a year ("60 books together in 2027",
-- or a page count). The owner or an admin sets it; every member's reading that year adds to
-- it, whatever the format, wherever they read.
--
-- * Books: books finished that year (finished_on in the year), the same rule as a personal
--   yearly goal. Single comic issues don't count as books (app.counts_as_book).
-- * Pages: pages read that year, scored like quests and the league (app.competition_pages:
--   furthest point only, 400 a book a day, no imports, logs recorded within two days).
--
-- Counted members are the ones quests count (app.quest_members): reading shared with the club
-- (everyone, or friends and clubs), and nobody in a block with another member. Progress is kept on the
-- row and re-counted at most every few minutes when someone looks (no schedule), so the
-- table itself is never read by clients: club_goal() is the only way in, and it shows a
-- member's own share only to people allowed to see that member's reading.

create table public.club_goals (
  club_id uuid not null references public.clubs (id) on delete cascade,
  year int not null,
  kind text not null,
  target int not null,
  -- The club's total so far, and each counted member's share: [{"user_id", "amount"}], most first.
  progress int not null default 0,
  standings jsonb not null default '[]'::jsonb,
  -- Members counted at the last count (app.quest_members).
  members int not null default 0,
  checked_at timestamptz,
  completed_at timestamptz,
  -- Members are told once a year when the club gets there, even if the target moves.
  reached_notified_at timestamptz,
  set_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (club_id, year),
  constraint club_goals_year check (year between 2000 and 2100),
  constraint club_goals_kind check (kind in ('books', 'pages')),
  constraint club_goals_target check (
    (kind = 'books' and target between 1 and 5000)
    or (kind = 'pages' and target between 100 and 5000000)
  )
);

create trigger club_goals_touch before update on public.club_goals
  for each row execute function app.touch_updated_at();

-- No policies: reads go through club_goal(), writes through set_club_goal().
alter table public.club_goals enable row level security;
revoke all on public.club_goals from anon, authenticated;
grant all on public.club_goals to service_role;

-- The year a club's goal screen is about on `p_now`: this year, except in December once this
-- year's goal is reached or was never set, when next year's is the one to plan.
create function app.club_goal_year(p_club uuid, p_now timestamptz default now())
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when extract(month from p_now at time zone 'UTC') = 12 and not exists (
      select 1 from public.club_goals g
      where g.club_id = p_club and g.year = extract(year from p_now at time zone 'UTC')::int and g.completed_at is null
    ) then extract(year from p_now at time zone 'UTC')::int + 1
    else extract(year from p_now at time zone 'UTC')::int
  end;
$$;

revoke execute on function app.club_goal_year(uuid, timestamptz) from public, anon, authenticated;

-- Re-count a goal if its last count is older than p_max_age. Once the year is over (and a
-- couple of days for late logs), the count is final.
create function app.refresh_club_goal(p_club uuid, p_year int, p_max_age interval default interval '5 minutes')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.club_goals%rowtype;
  v_members uuid[];
  v_from timestamptz := make_timestamptz(p_year, 1, 1, 0, 0, 0, 'UTC');
  v_to timestamptz := make_timestamptz(p_year + 1, 1, 1, 0, 0, 0, 'UTC');
  v_standings jsonb;
  v_progress int;
  v_reached boolean;
begin
  select * into g from public.club_goals
  where club_id = p_club and year = p_year
  for update skip locked;
  if not found then
    return;
  end if;
  if g.checked_at is not null
    and (g.checked_at > now() - p_max_age or g.checked_at > v_to + interval '2 days') then
    return;
  end if;

  v_members := coalesce((select array_agg(m) from app.quest_members(p_club) m), '{}');

  if now() < v_from then
    v_standings := '[]'::jsonb;
  elsif g.kind = 'books' then
    select coalesce(jsonb_agg(jsonb_build_object('user_id', s.user_id, 'amount', s.amount) order by s.amount desc, s.user_id), '[]'::jsonb)
    into v_standings
    from (
      select ub.user_id, count(*)::int as amount
      from public.user_books ub
      where ub.user_id = any (v_members)
        and ub.status = 'finished'
        and ub.finished_on >= make_date(p_year, 1, 1)
        and ub.finished_on <= make_date(p_year, 12, 31)
        and app.counts_as_book(ub.book_id)
      group by ub.user_id
    ) s;
  else
    select coalesce(jsonb_agg(jsonb_build_object('user_id', s.user_id, 'amount', s.amount) order by s.amount desc, s.user_id), '[]'::jsonb)
    into v_standings
    from (
      select c.user_id, round(sum(c.pages))::int as amount
      from app.competition_pages(v_members, v_from, least(v_to, now()), 'UTC') c
      group by c.user_id
      having round(sum(c.pages)) > 0
    ) s;
  end if;

  select coalesce(sum((s ->> 'amount')::int), 0)::int into v_progress from jsonb_array_elements(v_standings) s;
  v_reached := v_progress >= g.target;

  update public.club_goals
  set progress = v_progress,
      standings = v_standings,
      members = cardinality(v_members),
      checked_at = now(),
      completed_at = case when v_reached then coalesce(g.completed_at, now()) end,
      reached_notified_at = case when v_reached then coalesce(g.reached_notified_at, now()) else g.reached_notified_at end
  where club_id = p_club and year = p_year;

  if v_reached and g.reached_notified_at is null then
    perform app.notify_club_members(
      p_club, 'club_goal', null, null,
      jsonb_build_object('goal_event', 'reached', 'year', p_year, 'goal_kind', g.kind, 'target', g.target)
    );
  end if;
end;
$$;

revoke execute on function app.refresh_club_goal(uuid, int, interval) from public, anon, authenticated;

-- Set, change or (with a null target) take down a club's goal for this year or next. Owner
-- and admins only. Members hear about it the first time a year's goal is set.
create function public.set_club_goal(p_club uuid, p_year int, p_kind text, p_target int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_this_year int := extract(year from now() at time zone 'UTC')::int;
  v_existed boolean;
begin
  if auth.uid() is null or not app.is_club_admin(p_club) then
    raise exception 'only the club''s owner or an admin can set its goal' using errcode = '42501';
  end if;
  if p_year is null or p_year not in (v_this_year, v_this_year + 1) then
    raise exception 'a goal can be set for this year or next' using errcode = '22023';
  end if;

  if p_target is null then
    delete from public.club_goals where club_id = p_club and year = p_year;
    return;
  end if;
  if p_kind not in ('books', 'pages') then
    raise exception 'a goal counts books or pages' using errcode = '22023';
  end if;
  if (p_kind = 'books' and p_target not between 1 and 5000)
    or (p_kind = 'pages' and p_target not between 100 and 5000000) then
    raise exception 'that target is out of range' using errcode = '22023';
  end if;

  v_existed := exists (select 1 from public.club_goals where club_id = p_club and year = p_year);
  insert into public.club_goals (club_id, year, kind, target, set_by)
  values (p_club, p_year, p_kind, p_target, auth.uid())
  on conflict (club_id, year) do update
    set kind = excluded.kind,
        target = excluded.target,
        set_by = excluded.set_by,
        -- A change of kind starts the count over; a new target is judged on the next count.
        progress = case when public.club_goals.kind = excluded.kind then public.club_goals.progress else 0 end,
        standings = case when public.club_goals.kind = excluded.kind then public.club_goals.standings else '[]'::jsonb end,
        checked_at = null;

  if not v_existed then
    perform app.notify_club_members(
      p_club, 'club_goal', auth.uid(), null,
      jsonb_build_object('goal_event', 'set', 'year', p_year, 'goal_kind', p_kind, 'target', p_target)
    );
  end if;
  perform app.refresh_club_goal(p_club, p_year, interval '0 seconds');
end;
$$;

revoke execute on function public.set_club_goal(uuid, int, text, int) from public, anon;
grant execute on function public.set_club_goal(uuid, int, text, int) to authenticated;

-- A club's goal for one year (by default the one its goal screen is about: see
-- app.club_goal_year). Always one row for a member, with target null when no goal is set,
-- so the screen can offer to set one. Nothing for anyone else.
create function public.club_goal(p_club uuid, p_year int default null)
returns table (
  year int,
  kind text,
  -- Null: no goal set for that year.
  target int,
  progress int,
  -- Members counted, and how many of them have added to it so far.
  members int,
  contributors int,
  -- What you've added (null when your reading isn't shared with the club, so you aren't counted).
  my_amount int,
  completed_at timestamptz,
  -- The owner or an admin is looking: they can set or change it.
  can_edit boolean,
  -- Up to five who've added the most, among the people you're allowed to see: [{"user_id", "amount"}].
  leaders jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_user uuid := auth.uid();
  v_year int;
  g public.club_goals%rowtype;
  v_counted boolean;
begin
  if v_user is null or not app.is_club_member(p_club) then
    return;
  end if;
  v_year := coalesce(p_year, app.club_goal_year(p_club));
  perform app.refresh_club_goal(p_club, v_year);
  select * into g from public.club_goals cg where cg.club_id = p_club and cg.year = v_year;
  v_counted := v_user in (select app.quest_members(p_club));

  if not found then
    return query select v_year, null::text, null::int, 0, 0, 0,
      case when v_counted then 0 end, null::timestamptz, app.is_club_admin(p_club), '[]'::jsonb;
    return;
  end if;

  return query select
    g.year, g.kind, g.target, g.progress, g.members,
    jsonb_array_length(g.standings),
    case when v_counted then coalesce((
      select (s ->> 'amount')::int from jsonb_array_elements(g.standings) s where (s ->> 'user_id')::uuid = v_user
    ), 0) end,
    g.completed_at,
    app.is_club_admin(p_club),
    coalesce((
      select jsonb_agg(t.s order by (t.s ->> 'amount')::int desc)
      from (
        select s from jsonb_array_elements(g.standings) s
        where app.can_see_reader((s ->> 'user_id')::uuid)
          and exists (
            select 1 from public.club_memberships m
            where m.club_id = p_club and m.user_id = (s ->> 'user_id')::uuid
          )
        order by (s ->> 'amount')::int desc
        limit 5
      ) t
    ), '[]'::jsonb);
end;
$$;

revoke execute on function public.club_goal(uuid, int) from public, anon;
grant execute on function public.club_goal(uuid, int) to authenticated;

-- ---------------------------------------------------------------------------
-- Notifications: a goal set, a goal reached (Club news)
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
  'club_quest',
  'club_goal',
  'feedback',
  'guestbook',
  'recommendation', 'recommendation_added', 'spot_note', 'spot_note_reached',
  'buddy_invite', 'buddy_joined'
));
