-- Keepsakes on the shelf of your choice.
--
-- Until now a reader's keepsakes were dealt out over their bookcase in the order they were
-- set out: the first at the end of the first section, the second in the second, and so on.
-- A keepsake couldn't be moved. Now tapping one on your own bookcase lets you pick the shelf
-- (section) it stands on: "reading", "finished-2025", "series-…", "shelf-<id>" and the other
-- section keys of src/domain/arrangement.ts and ios/Aurora/Shelf/Arrangement.swift.
--
-- bookcase_keepsake_spots maps a keepsake to the section key it stands in. A keepsake with
-- no spot, or whose section isn't in the bookcase being shown (another arrangement, an empty
-- section), is placed as before among the sections nobody chose. A spot is kept when its
-- keepsake is put away, so setting it out again puts it back where it stood.
--
-- Apps that don't know the column ignore it: their keepsakes stand where they always did.

-- An object of known keepsakes to non-empty section keys.
create function app.is_keepsake_spots(p jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p is not null
    and jsonb_typeof(p) = 'object'
    and coalesce((
      select bool_and(
        app.keepsake_stamp(e.key) is not null
        and jsonb_typeof(e.value) = 'string'
        and length(e.value #>> '{}') between 1 and 200
      )
      from jsonb_each(p) as e
    ), true);
$$;

alter table public.user_settings
  add column bookcase_keepsake_spots jsonb not null default '{}'::jsonb,
  add constraint user_settings_bookcase_keepsake_spots check (coalesce(app.is_keepsake_spots(bookcase_keepsake_spots), false));

-- profile_bookcase() gains the spots, for the keepsakes it shows. The return type changes,
-- so it is dropped and made again; apps that don't know the new column ignore it.
drop function public.profile_bookcase(uuid);

create function public.profile_bookcase(p_user uuid)
returns table (arrange text, stack_series boolean, show_dates boolean, pinned text[], shelf text, keepsakes text[], keepsake_spots jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  with shown as (
    -- Only the keepsakes whose stamp they hold, in the order they set them out.
    select k.key, k.n
    from public.user_settings s
    cross join lateral unnest(s.bookcase_keepsakes) with ordinality as k(key, n)
    where s.user_id = p_user
      and exists (
        select 1 from public.user_achievements a
        where a.user_id = p_user and a.key = app.keepsake_stamp(k.key)
      )
  )
  select
    coalesce(s.bookcase_arrange, 'status'),
    coalesce(s.bookcase_stack_series, false),
    coalesce(s.bookcase_show_dates, true),
    coalesce(s.bookcase_pinned, '{}'::text[]),
    coalesce(s.bookcase_shelf, 'none'),
    coalesce((select array_agg(shown.key order by shown.n) from shown), '{}'::text[]),
    -- Where those keepsakes stand; the spots of keepsakes put away stay private.
    coalesce(
      (select jsonb_object_agg(e.key, e.value)
       from jsonb_each(s.bookcase_keepsake_spots) as e
       where e.key in (select shown.key from shown)),
      '{}'::jsonb
    )
  from (select p_user as id) u
  left join public.user_settings s on s.user_id = u.id
  where app.can_see_reader(p_user);
$$;

revoke execute on function public.profile_bookcase(uuid) from public, anon;
grant execute on function public.profile_bookcase(uuid) to authenticated;
