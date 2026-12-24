-- Bookends, one at a time: the left one for starting your first book, the right one for
-- finishing it.
--
-- The bookends were one keepsake, earned with Bookworm (finish your first book). Now they are two,
-- each earned, set out and moved on its own:
--
--   bookend_left  the left one, with a new stamp, Beginnings (start your first book)
--   bookends      the right one, still with Bookworm. It keeps its old name here, so apps that
--                 don't know the left one go on showing the pair they always drew.
--
-- Whoever had the bookends on their shelves gets the left one too: at the start of the section the
-- right one ends, or right beside it when they had moved the pair. That takes a place of its own, so the most you can set out goes from six to seven and
-- nobody has to put one away. Lists here match src/domain/shelf-look.ts and
-- ios/Aurora/Domain/ShelfLook.swift.

-- ---------------------------------------------------------------------------
-- The stamp
-- ---------------------------------------------------------------------------

insert into public.achievements (key, category, position, thresholds, yearly, hidden) values
  ('beginnings', 'milestones', 5, '{1}', false, false);

-- From 20270105000100_competition.sql, plus Beginnings: any book you have started counts,
-- finished and put down ones too.
create or replace function app.achievement_values(p_user uuid, p_tz text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select app.reading_achievement_values(p_user, p_tz)
    || app.social_achievement_values(p_user)
    || app.competition_achievement_values(p_user)
    || jsonb_build_object('beginnings', case when exists (
         select 1 from public.user_books ub
         where ub.user_id = p_user and ub.status <> 'want_to_read'
       ) then 1 else 0 end);
$$;

-- Readers who have already started a book hold it straight away. It is dated like their first
-- stamps and marked as seen: it doesn't pop up, and doesn't push their newest stamps aside.
insert into public.user_achievements (user_id, key, level, earned_at, seen_at, backfilled)
select s.user_id, 'beginnings', 1,
  coalesce((select ua.earned_at from public.user_achievements ua where ua.user_id = s.user_id and ua.key = 'bookworm' and ua.level = 1), s.first_synced_at),
  now(), true
from app.achievement_syncs s
where exists (select 1 from public.user_achievements ua where ua.user_id = s.user_id and ua.key = 'bookworm')
   or exists (select 1 from public.user_books ub where ub.user_id = s.user_id and ub.status <> 'want_to_read')
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- The keepsake
-- ---------------------------------------------------------------------------

-- From 20270216000100_shelf_look.sql, with the left bookend.
create or replace function app.keepsake_stamp(p_keepsake text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_keepsake
    when 'bookend_left' then 'beginnings'
    when 'bookends' then 'bookworm'
    when 'plant' then 'on_a_roll'
    when 'candle' then 'page_turner'
    when 'mug' then 'ready_for_book_club'
    when 'hourglass' then 'time_traveller'
    when 'globe' then 'explorer'
    when 'inkwell' then 'critic'
    when 'trophy' then 'goal_getter'
    when 'cat' then 'regular'
    when 'tome' then 'doorstopper'
  end;
$$;

-- Up to seven known keepsakes, none twice.
create or replace function app.is_keepsake_list(p text[])
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p is not null
    and cardinality(p) <= 7
    and array_position(p, null) is null
    and coalesce((select count(distinct k) = count(*) and bool_and(app.keepsake_stamp(k) is not null) from unnest(p) as k), true);
$$;

-- Bookends already set out become a pair, and the right one stays where it was. The left one goes at
-- the end of the list, so no other keepsake's turn changes; one that finds its own shelf stands at
-- the start of the right one's (`turn` and keepsakeGaps in shelf-look.ts). A moved pair needs a spot for the left one too,
-- also when it is put away: the spot is kept for when it comes back.
update public.user_settings s
set
  bookcase_keepsakes = case
    when 'bookends' = any (s.bookcase_keepsakes) then s.bookcase_keepsakes || 'bookend_left'::text
    else s.bookcase_keepsakes
  end,
  bookcase_keepsake_spots = case
    when s.bookcase_keepsake_spots ? 'bookends' then s.bookcase_keepsake_spots || jsonb_build_object('bookend_left',
      case
        when s.bookcase_keepsake_spots -> 'bookends' ? 'order' then jsonb_set(
          s.bookcase_keepsake_spots -> 'bookends', '{order}',
          to_jsonb(greatest(-1000, (s.bookcase_keepsake_spots -> 'bookends' ->> 'order')::numeric - 0.001)))
        else s.bookcase_keepsake_spots -> 'bookends'
      end)
    else s.bookcase_keepsake_spots
  end
where 'bookends' = any (s.bookcase_keepsakes) or s.bookcase_keepsake_spots ? 'bookends';
