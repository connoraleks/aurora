-- Genre shelves: "Arrange by Genre" in the Library and on a profile.
--
-- A book's genres live in books.subjects (a few slugs from app.genre_slugs(), most fitting
-- first), filled in the first time someone opens the book or Discover. Most books in
-- people's libraries have never been opened that way, so:
--   * a catch-up job (the website, once an hour, as the service role) works through the books
--     on someone's shelf that have no genres yet: genre_catch_up_batch() hands it a batch and
--     genre_catch_up_save() stores what it found;
--   * a reader can set the genre of their own copy (user_books.own_genre) when the catalog has
--     none or the wrong one. Like the series fix, it never changes the book for anyone else;
--   * a profile's bookcase can be arranged by genre too.

alter table public.user_books
  add column own_genre text,
  add constraint user_books_own_genre check (own_genre is null or own_genre = any (app.genre_slugs()));

alter table public.user_settings
  drop constraint user_settings_bookcase_arrange,
  add constraint user_settings_bookcase_arrange
    check (bookcase_arrange in ('year', 'status', 'series', 'author', 'genre', 'shelves'));

-- Books on someone's shelf with no genres: never looked up first, then the ones a lookup
-- found nothing for more than 30 days ago (catalogs fill in over time).
create function public.genre_catch_up_batch(p_limit int default 40)
returns table (id uuid, title text, authors text[], isbn13 text, open_library_id text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.title, b.authors, b.isbn13, b.open_library_id
  from public.books b
  where cardinality(b.subjects) = 0
    and (b.subjects_checked_at is null or b.subjects_checked_at < now() - interval '30 days')
    -- Comics shelve under Graphic novels without a lookup.
    and b.comic_kind is null
    and exists (select 1 from public.user_books ub where ub.book_id = b.id)
  order by b.subjects_checked_at nulls first, b.created_at
  limit least(greatest(coalesce(p_limit, 40), 1), 200);
$$;

revoke execute on function public.genre_catch_up_batch(int) from public, anon, authenticated;
grant execute on function public.genre_catch_up_batch(int) to service_role;

-- Stores a lookup's result (also "found none", so the book waits 30 days before the next
-- try). Only known slugs are kept, and a book that has genres by now is left alone.
create function public.genre_catch_up_save(p_book uuid, p_subjects text[])
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.books
  set subjects = coalesce((
        select array_agg(s order by ord)
        from unnest(p_subjects) with ordinality as t (s, ord)
        where s = any (app.genre_slugs()) and ord <= 6
      ), '{}'),
      subjects_checked_at = now()
  where id = p_book
    and cardinality(subjects) = 0;
$$;

revoke execute on function public.genre_catch_up_save(uuid, text[]) from public, anon, authenticated;
grant execute on function public.genre_catch_up_save(uuid, text[]) to service_role;
