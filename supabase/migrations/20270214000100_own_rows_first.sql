-- Own rows first (performance audit 2026-12-17).
--
-- Reading your own library, progress, goal, shelves or achievements ran app.visible_readers()
-- (every friend, club mate and public reader, each checked with app.can_see_reader) before
-- Postgres would hand back a single row, although your own rows are always visible. Measured
-- on the live database for a reader's own books: 16.7 ms (11 ms of it in visible_readers) on a
-- fresh connection, 2.4 ms with the check below. It grows with the number of friends and club
-- mates, and every Library, Home, stats and iPhone load reads these tables.
--
-- Each policy now asks "is this row mine?" first. Postgres stops there for your own rows and
-- only works out visible_readers() for someone else's. visible_readers() and can_see_reader()
-- already count you as visible, so who can see what is unchanged.

alter policy user_books_select on public.user_books
  using (user_id = (select auth.uid()) or user_id in (select app.visible_readers()));

alter policy progress_select on public.progress_events
  using (user_id = (select auth.uid()) or user_id in (select app.visible_readers()));

alter policy reading_goals_select on public.reading_goals
  using (user_id = (select auth.uid()) or user_id in (select app.visible_readers()));

alter policy collections_select on public.collections
  using (user_id = (select auth.uid()) or user_id in (select app.visible_readers()));

-- Was app.can_see_reader(user_id): a function call for every row, own rows included.
alter policy user_achievements_select on public.user_achievements
  using (user_id = (select auth.uid()) or app.can_see_reader(user_id));

-- book_stacks had two SELECT policies (own, visible), which Postgres ran for every row
-- (Supabase's multiple_permissive_policies warning). One policy, own rows first.
drop policy book_stacks_select_own on public.book_stacks;
alter policy book_stacks_select_visible on public.book_stacks
  using (user_id = (select auth.uid()) or user_id in (select app.visible_readers()));
