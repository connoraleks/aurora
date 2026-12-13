-- The book page: a stored description for every book, and which of your friends and
-- clubmates have the book (reading, finished, want to read).

-- books.description has existed since the first schema but nothing filled it. The first
-- reader to open a book's page looks it up (Open Library, then Google Books) and saves it.
alter table public.books
  add column description_source text,
  add column details_checked_at timestamptz,
  add constraint books_description_source check (description_source is null or description_source in ('open_library', 'google_books')),
  add constraint books_description_length check (description is null or char_length(description) <= 6000);

-- Any signed-in reader's visit can fill in a book's description, once. A description that
-- is already there (an import) is kept. Null is a valid answer: "looked, found nothing".
create function public.set_book_details(p_book uuid, p_description text, p_source text)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.books
  set description = coalesce(description, nullif(left(trim(p_description), 6000), '')),
      description_source = case
        when description is not null then description_source
        when nullif(trim(p_description), '') is null then null
        when p_source in ('open_library', 'google_books') then p_source
        else null
      end,
      details_checked_at = now()
  where id = p_book
    and auth.uid() is not null
    and details_checked_at is null;
$$;

revoke execute on function public.set_book_details(uuid, text, text) from public, anon;
grant execute on function public.set_book_details(uuid, text, text) to authenticated;

-- Friends and clubmates who have this book (any catalog copy of the same work), with where
-- they are in it. Same privacy rule as their shelves: only readers whose reading you can
-- see, never strangers with public shelves, never blocked people.
create function public.book_people(p_book uuid)
returns table (
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  status public.shelf_status,
  progress_percent numeric,
  format public.reading_format,
  rating int,
  is_friend boolean,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  with target as (
    select app.book_match_key(b.open_library_id, b.title, b.authors) as k
    from public.books b
    where b.id = p_book
  ),
  mine as (
    select ub.user_id, ub.status, ub.progress_percent, ub.format, ub.rating, ub.updated_at, ub.book_id
    from public.user_books ub
    where auth.uid() is not null
      and ub.user_id <> auth.uid()
      and ub.user_id in (select app.visible_readers())
      and (app.are_friends(auth.uid(), ub.user_id) or app.shares_club(auth.uid(), ub.user_id))
  ),
  rows as (
    select distinct on (m.user_id) m.*
    from mine m
    join public.books b on b.id = m.book_id
    where m.book_id = p_book
       or app.book_match_key(b.open_library_id, b.title, b.authors) = (select k from target)
    -- One row per person: the copy they have got furthest with.
    order by m.user_id, (m.status = 'finished') desc, m.progress_percent desc, m.updated_at desc
  )
  select r.user_id, p.username, p.display_name, p.avatar_url, r.status,
    case when r.status = 'finished' then 100 else r.progress_percent end,
    r.format, r.rating::int, app.are_friends(auth.uid(), r.user_id), r.updated_at
  from rows r
  join public.profiles p on p.id = r.user_id
  order by r.updated_at desc
  limit 60;
$$;

revoke execute on function public.book_people(uuid) from public, anon;
grant execute on function public.book_people(uuid) to authenticated;
