-- Shelf back: what's drawn behind the books and keepsakes on a shelf, so pale ones (the
-- hourglass's glass, a white cover) stand out from the page.
--
--   none   nothing, as before
--   blur   a soft haze in a deep shade of the page's color (what everyone starts with)
--   wood   a panel in the shelf's own wood
--   color  a panel in the color of the reader's cards (the page's while cards are see-through)
--
-- It comes with a shelf style: a bookcase with none (bookcase_shelf = 'none') has no back.
-- The names match src/domain/shelf-look.ts and ios/Aurora/Domain/ShelfLook.swift. Apps that
-- don't know the column ignore it, and saving from them leaves it as it was.

alter table public.user_settings
  add column bookcase_back text not null default 'blur',
  add constraint user_settings_bookcase_back check (bookcase_back in ('none', 'blur', 'wood', 'color'));

-- profile_bookcase() gains the back. The return type changes, so it is dropped and made again
-- (from 20270309000100_keepsake_spots.sql, otherwise unchanged).
drop function public.profile_bookcase(uuid);

create function public.profile_bookcase(p_user uuid)
returns table (arrange text, stack_series boolean, show_dates boolean, pinned text[], shelf text, keepsakes text[], keepsake_spots jsonb, back text)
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
    -- Where those keepsakes stand; the spots of keepsakes put away stay private. A book the
    -- reader keeps private isn't named to anyone else: to them the keepsake stands at the end.
    coalesce(
      (select jsonb_object_agg(e.key, case
         when p_user is distinct from (select auth.uid()) and exists (
           select 1 from public.user_books ub
           where ub.user_id = p_user and ub.private and ub.id::text = e.value ->> 'before'
         ) then e.value - 'before'
         else e.value
       end)
       from jsonb_each(s.bookcase_keepsake_spots) as e
       where e.key in (select shown.key from shown)),
      '{}'::jsonb
    ),
    coalesce(s.bookcase_back, 'blur')
  from (select p_user as id) u
  left join public.user_settings s on s.user_id = u.id
  where app.can_see_reader(p_user);
$$;

revoke execute on function public.profile_bookcase(uuid) from public, anon;
grant execute on function public.profile_bookcase(uuid) to authenticated;
