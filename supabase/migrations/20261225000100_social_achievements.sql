-- Achievements, phase B: friends and clubs, Explorer, and cheers on achievements.
--
-- * Ten friends-and-clubs achievements (category 'social') and Explorer (range), now that
--   books carry genre subjects.
-- * app.achievement_values() becomes reading values (the old function, renamed) merged with
--   social values, so sync_achievements() and achievement_board() pick them up unchanged.
-- * Club invites now remember who joined through them, for Recruiter. Only joins from now on
--   count: nothing recorded who used an invite before.
-- * Cheers work on an earned achievement as well as on progress, so a friend's new stamp in
--   the feed can be cheered. Backfilled achievements never show in the feed.

-- ---------------------------------------------------------------------------
-- Catalog
-- ---------------------------------------------------------------------------

alter table public.achievements drop constraint achievements_category;
alter table public.achievements
  add constraint achievements_category check (category in ('milestones', 'range', 'social', 'hidden'));

insert into public.achievements (key, category, position, thresholds, yearly, hidden) values
  ('explorer',             'range',  90, '{5,10,20}',    false, false),
  ('cheerleader',          'social', 10, '{10,100,500}', false, false),
  ('crowd_favourite',      'social', 20, '{10,100,500}', false, false),
  ('ready_for_book_club',  'social', 30, '{1}',          false, false),
  ('perfect_attendance',   'social', 40, '{3,6,12}',     false, false),
  ('conversation_starter', 'social', 50, '{5}',          false, false),
  ('matchmaker',           'social', 60, '{1}',          false, false),
  ('kingmaker',            'social', 70, '{1}',          false, false),
  ('recruiter',            'social', 80, '{1}',          false, false),
  ('buddy_read',           'social', 90, '{1}',          false, false),
  ('founding_member',      'social', 100, '{1}',         false, false);

-- ---------------------------------------------------------------------------
-- Who joined through whose invite
-- ---------------------------------------------------------------------------

create table app.club_invite_joins (
  invite_id uuid not null references public.club_invites (id) on delete cascade,
  club_id uuid not null references public.clubs (id) on delete cascade,
  inviter_id uuid references public.profiles (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (invite_id, user_id)
);

create index club_invite_joins_inviter_idx on app.club_invite_joins (inviter_id);

-- redeem_club_invite() bumps use_count only when someone new joins, as that person.
create function app.club_invites_record_join()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.use_count > old.use_count and auth.uid() is not null then
    insert into app.club_invite_joins (invite_id, club_id, inviter_id, user_id)
    values (new.id, new.club_id, new.created_by, auth.uid())
    on conflict do nothing;
  end if;
  return new;
end;
$$;

create trigger club_invites_record_join after update of use_count on public.club_invites
  for each row execute function app.club_invites_record_join();

-- ---------------------------------------------------------------------------
-- Values
-- ---------------------------------------------------------------------------

alter function app.achievement_values(uuid, text) rename to reading_achievement_values;

create function app.social_achievement_values(p_user uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with finished as (
    select ub.book_id, ub.finished_on, b.subjects
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.user_id = p_user and ub.status = 'finished' and app.counts_as_book(ub.book_id)
  ),
  -- Past meetings about a club read, in clubs you belong to, and whether you'd finished it
  -- by the time the meeting started (any format: a logged finish or the finish date).
  meetings as (
    select m.id,
      exists (
        select 1 from public.meeting_rsvps r
        where r.meeting_id = m.id and r.user_id = p_user and r.response = 'going'
      ) as going,
      (
        exists (
          select 1 from public.progress_events e
          where e.user_id = p_user and e.book_id = cb.book_id and e.percent >= 100 and e.created_at <= m.starts_at
        )
        or exists (
          select 1 from public.user_books ub
          where ub.user_id = p_user and ub.book_id = cb.book_id and ub.status = 'finished'
            and ub.finished_on < (m.starts_at at time zone m.timezone)::date
        )
      ) as ready
    from public.meetings m
    join public.club_books cb on cb.id = m.club_book_id
    join public.club_memberships cm on cm.club_id = m.club_id and cm.user_id = p_user
    where m.starts_at <= now()
  ),
  -- Closed votes and the nomination that won each.
  winners as (
    select r.id as round_id, r.club_id, r.closed_at, n.book_id, n.nominated_by, n.from_overlap
    from public.book_rounds r
    join public.round_nominations n on n.round_id = r.id and n.book_id = r.winner_book_id
    where r.status = 'closed'
  )
  select jsonb_build_object(
    'explorer', (select count(distinct s) from finished f, unnest(f.subjects) s),
    'cheerleader', (select count(*) from public.cheers c where c.from_user = p_user),
    'crowd_favourite', (select count(*) from public.cheers c where c.to_user = p_user),
    'ready_for_book_club', (select count(*) from meetings where ready),
    'perfect_attendance', (select count(*) from meetings where ready and going),
    'conversation_starter', (
      select count(*) from public.comments c
      where c.author_id = p_user and c.parent_id is null and c.deleted_at is null and c.hidden_at is null
        and exists (
          select 1 from public.comments r
          where r.parent_id = c.id and r.author_id is distinct from p_user and r.deleted_at is null
        )
    ),
    -- A wishlist overlap you were part of (you'd shelved it and brought a list) won the vote.
    'matchmaker', (
      select count(*) from winners w
      where w.from_overlap
        and exists (select 1 from public.club_wishlists cw where cw.club_id = w.club_id and cw.user_id = p_user)
        and exists (
          select 1 from public.user_books ub
          where ub.user_id = p_user and ub.book_id = w.book_id and ub.created_at <= coalesce(w.closed_at, now())
        )
    ),
    'kingmaker', (select count(*) from winners w where w.nominated_by = p_user),
    -- People who joined a club through your invite and have put a book on their shelf.
    'recruiter', (
      select count(distinct j.user_id) from app.club_invite_joins j
      where j.inviter_id = p_user and j.user_id <> p_user
        and exists (select 1 from public.user_books ub where ub.user_id = j.user_id)
    ),
    -- The same book finished within a week of a friend.
    'buddy_read', (
      select count(distinct f.book_id) from finished f
      join public.user_books o on o.book_id = f.book_id and o.user_id <> p_user and o.status = 'finished'
      where f.finished_on is not null and o.finished_on is not null
        and abs(f.finished_on - o.finished_on) <= 7
        and app.are_friends(p_user, o.user_id)
    ),
    -- Joined within a month of the club starting, and the club has passed its first year.
    'founding_member', (
      select count(*) from public.club_memberships cm
      join public.clubs c on c.id = cm.club_id
      where cm.user_id = p_user
        and cm.joined_at <= c.created_at + interval '30 days'
        and c.created_at <= now() - interval '1 year'
    )
  );
$$;

create function app.achievement_values(p_user uuid, p_tz text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.reading_achievement_values(p_user, p_tz) || app.social_achievement_values(p_user);
$$;

-- ---------------------------------------------------------------------------
-- Cheers on achievements
-- ---------------------------------------------------------------------------

alter table public.user_achievements add column id bigint generated always as identity;
alter table public.user_achievements add constraint user_achievements_id_key unique (id);

alter table public.cheers
  alter column progress_event_id drop not null,
  add column user_achievement_id bigint references public.user_achievements (id) on delete cascade,
  add constraint cheers_one_subject check (num_nonnulls(progress_event_id, user_achievement_id) = 1),
  add constraint cheers_achievement_unique unique (user_achievement_id, from_user, emoji);

create index cheers_achievement_idx on public.cheers (user_achievement_id) where user_achievement_id is not null;

create or replace function app.cheers_fill()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
begin
  if new.user_achievement_id is not null then
    -- Only achievements earned along the way, not the backfill.
    select ua.user_id into v_owner from public.user_achievements ua
    where ua.id = new.user_achievement_id and not ua.backfilled;
  else
    select e.user_id into v_owner from public.progress_events e where e.id = new.progress_event_id;
  end if;
  if v_owner is null or not app.can_see_reader(v_owner) then
    raise exception 'progress not found' using errcode = '42501';
  end if;
  if v_owner = auth.uid() then
    raise exception 'you can''t cheer your own progress' using errcode = '22023';
  end if;
  new.to_user := v_owner;
  return new;
end;
$$;

-- Every field is set each time, so a folded notification shows the latest cheer's subject.
create or replace function app.notify_cheers()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_book uuid;
  v_title text;
  v_key text;
  v_level int;
begin
  if new.user_achievement_id is not null then
    select ua.key, ua.level into v_key, v_level from public.user_achievements ua where ua.id = new.user_achievement_id;
  else
    select e.book_id, b.title into v_book, v_title
    from public.progress_events e join public.books b on b.id = e.book_id
    where e.id = new.progress_event_id;
  end if;
  perform app.notify(
    new.to_user, 'cheer', new.from_user, null, null,
    jsonb_build_object(
      'emoji', new.emoji,
      'progress_event_id', new.progress_event_id,
      'book_id', v_book,
      'book_title', v_title,
      'achievement_key', v_key,
      'achievement_level', v_level
    ),
    'cheer'
  );
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Feed: achievements friends and clubmates earned lately (never the backfill), with cheers
-- ---------------------------------------------------------------------------

create function public.achievement_feed(p_users uuid[], p_days int default 14, p_limit int default 20)
returns table (
  id bigint,
  user_id uuid,
  key text,
  level int,
  level_count int,
  yearly boolean,
  earned_at timestamptz,
  cheers jsonb
)
language sql
stable
set search_path = ''
as $$
  -- Runs as the caller: user_achievements and cheers RLS decide what shows.
  select ua.id, ua.user_id, ua.key, ua.level, cardinality(a.thresholds), a.yearly, ua.earned_at,
    coalesce(
      (select jsonb_agg(jsonb_build_object('emoji', c.emoji, 'from_user', c.from_user)) from public.cheers c where c.user_achievement_id = ua.id),
      '[]'::jsonb
    )
  from public.user_achievements ua
  join public.achievements a on a.key = ua.key
  where ua.user_id = any (p_users)
    and ua.user_id <> auth.uid()
    and not ua.backfilled
    and ua.earned_at > now() - make_interval(days => least(greatest(p_days, 1), 90))
  order by ua.earned_at desc
  limit least(greatest(p_limit, 1), 100);
$$;

revoke execute on function public.achievement_feed(uuid[], int, int) from public, anon;
grant execute on function public.achievement_feed(uuid[], int, int) to authenticated;
