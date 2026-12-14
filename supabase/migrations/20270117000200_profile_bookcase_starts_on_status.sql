-- The bookcase on a profile starts arranged by Status (Read as one shelf, latest first), like
-- the Library now does, instead of Year read. Connor's call, 2026-12-14.
--
-- The profile's arrangement has only existed since 20270115000100, with 'year' as the stored
-- default, so a row that still has every bookcase setting at its default has never been
-- changed in "How others see your bookcase": those move to Status too. A reader who changed
-- anything there (stacked series, hid dates, pinned a group, picked another arrangement)
-- keeps exactly what they chose, Year read included.

alter table public.user_settings alter column bookcase_arrange set default 'status';

update public.user_settings
set bookcase_arrange = 'status'
where bookcase_arrange = 'year'
  and not bookcase_stack_series
  and bookcase_show_dates
  and bookcase_pinned = '{}';

-- A reader with no settings row gets the same defaults.
create or replace function public.profile_bookcase(p_user uuid)
returns table (arrange text, stack_series boolean, show_dates boolean, pinned text[])
language sql
stable
security definer
set search_path = ''
as $$
  select
    coalesce(s.bookcase_arrange, 'status'),
    coalesce(s.bookcase_stack_series, false),
    coalesce(s.bookcase_show_dates, true),
    coalesce(s.bookcase_pinned, '{}'::text[])
  from (select p_user as id) u
  left join public.user_settings s on s.user_id = u.id
  where app.can_see_reader(p_user);
$$;
