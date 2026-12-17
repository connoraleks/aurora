-- Shelf look and keepsakes.
--
-- A reader can choose the shelf their bookcase stands on (oak, walnut, white or glass; none
-- keeps today's look) and set out up to six keepsakes on it: small objects that come with
-- stamps they've earned (bookends for the first finished book, a plant for a week-long
-- streak, and so on). Both are part of "how others see your bookcase", so they live with the
-- other bookcase_* settings and reach other people through profile_bookcase().
--
-- A keepsake only shows to others while its stamp is earned: profile_bookcase() leaves out
-- any the reader hasn't earned, whatever the settings row says.

-- The stamp (public.achievements.key) a keepsake comes with; null for an unknown keepsake.
create function app.keepsake_stamp(p_keepsake text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_keepsake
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

-- Up to six known keepsakes, none twice.
create function app.is_keepsake_list(p text[])
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p is not null
    and cardinality(p) <= 6
    and array_position(p, null) is null
    and coalesce((select count(distinct k) = count(*) and bool_and(app.keepsake_stamp(k) is not null) from unnest(p) as k), true);
$$;

alter table public.user_settings
  add column bookcase_shelf text not null default 'none',
  add column bookcase_keepsakes text[] not null default '{}',
  add constraint user_settings_bookcase_shelf check (bookcase_shelf in ('none', 'oak', 'walnut', 'white', 'glass')),
  add constraint user_settings_bookcase_keepsakes check (coalesce(app.is_keepsake_list(bookcase_keepsakes), false));

-- profile_bookcase() gains the shelf and the keepsakes. The return type changes, so it is
-- dropped and made again; apps that don't know the new columns ignore them.
drop function public.profile_bookcase(uuid);

create function public.profile_bookcase(p_user uuid)
returns table (arrange text, stack_series boolean, show_dates boolean, pinned text[], shelf text, keepsakes text[])
language sql
stable
security definer
set search_path = ''
as $$
  select
    coalesce(s.bookcase_arrange, 'status'),
    coalesce(s.bookcase_stack_series, false),
    coalesce(s.bookcase_show_dates, true),
    coalesce(s.bookcase_pinned, '{}'::text[]),
    coalesce(s.bookcase_shelf, 'none'),
    -- Only the keepsakes whose stamp they hold, in the order they set them out.
    coalesce(
      (select array_agg(k.key order by k.n)
       from unnest(s.bookcase_keepsakes) with ordinality as k(key, n)
       where exists (
         select 1 from public.user_achievements a
         where a.user_id = p_user and a.key = app.keepsake_stamp(k.key)
       )),
      '{}'::text[]
    )
  from (select p_user as id) u
  left join public.user_settings s on s.user_id = u.id
  where app.can_see_reader(p_user);
$$;

revoke execute on function public.profile_bookcase(uuid) from public, anon;
grant execute on function public.profile_bookcase(uuid) to authenticated;
