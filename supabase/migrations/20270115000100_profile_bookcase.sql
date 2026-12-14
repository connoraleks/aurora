-- How others see your bookcase.
--
-- Until now the person looking at a profile chose how its bookcase was sorted, always saw
-- the years books were read in, and never saw the owner's stacks. Now the owner decides:
--   * bookcase_arrange / bookcase_stack_series: how their profile's bookcase is arranged
--     (the same choices as the Library's Arrange menu; their own Library keeps its own,
--     per-device choice);
--   * bookcase_show_dates: whether the profile shows when they read each book;
--   * bookcase_pinned: groups (section keys of the arrangement: a series, an author, one of
--     their shelves) shown first.
-- user_settings is readable only by its owner, so people who can see the reader get the
-- arrangement from profile_bookcase(), the books from profile_shelf() (which blanks the
-- dates when the owner hides them), and the owner's stacks from book_stacks.
--
-- Hiding dates covers the profile's bookcase. It is not a lock on the dates themselves:
-- people who can see the reader can still read user_books (the friends feed, clubs and
-- app versions already installed do), which Connor chose over rebuilding those on functions.

alter table public.user_settings
  add column bookcase_arrange text not null default 'year',
  add column bookcase_stack_series boolean not null default false,
  add column bookcase_show_dates boolean not null default true,
  add column bookcase_pinned text[] not null default '{}',
  add constraint user_settings_bookcase_arrange check (bookcase_arrange in ('year', 'status', 'series', 'author', 'shelves')),
  add constraint user_settings_bookcase_pinned check (cardinality(bookcase_pinned) <= 24);

-- The owner's choices, for anyone who can see their reading (no row otherwise). A reader who
-- never opened the sheet gets the defaults.
create function public.profile_bookcase(p_user uuid)
returns table (arrange text, stack_series boolean, show_dates boolean, pinned text[])
language sql
stable
security definer
set search_path = ''
as $$
  select
    coalesce(s.bookcase_arrange, 'year'),
    coalesce(s.bookcase_stack_series, false),
    coalesce(s.bookcase_show_dates, true),
    coalesce(s.bookcase_pinned, '{}'::text[])
  from (select p_user as id) u
  left join public.user_settings s on s.user_id = u.id
  where app.can_see_reader(p_user);
$$;

revoke execute on function public.profile_bookcase(uuid) from public, anon;
grant execute on function public.profile_bookcase(uuid) to authenticated;

create function app.hides_reading_dates(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user is distinct from auth.uid()
    and not coalesce((select s.bookcase_show_dates from public.user_settings s where s.user_id = p_user), true);
$$;

revoke execute on function app.hides_reading_dates(uuid) from public, anon;
grant execute on function app.hides_reading_dates(uuid) to authenticated;

-- A reader's shelf as their profile shows it: the rows the caller may see (RLS applies, this
-- runs as the caller), with the start and finish dates blanked when the owner hides them
-- from others. Returns user_books rows, so the API can embed the book as it does for the table.
create function public.profile_shelf(p_user uuid)
returns setof public.user_books
language sql
stable
set search_path = ''
as $$
  select (
    case
      when h.hide then jsonb_populate_record(ub, '{"finished_on": null, "started_on": null}'::jsonb)
      else ub
    end
  ).*
  from public.user_books ub
  cross join (select app.hides_reading_dates(p_user) as hide) h
  where ub.user_id = p_user;
$$;

revoke execute on function public.profile_shelf(uuid) from public, anon;
grant execute on function public.profile_shelf(uuid) to authenticated;

-- Stacks show on the owner's profile, to the people who can see their reading.
create policy book_stacks_select_visible on public.book_stacks for select to authenticated
  using (user_id in (select app.visible_readers()));
