-- One answer to "which cover does this book show", for the website, the iPhone app and
-- the functions in here.
--
-- A book has up to three covers: the catalog's (books.cover_url), the one a reader picked
-- for their copy (user_books.cover_url) and the one a club shows (club_books.cover_url).
-- Until now every query read books.cover_url and swapped the right one in by hand, in about
-- twenty places across three codebases, and the places that forgot showed the wrong cover
-- (the Theme menu, friends' quotes, notes between friends, duels).
--
-- The rule:
--   1. A book shown as someone's (their shelf, activity, quote, Top 8) wears their cover.
--   2. A book shown in a club wears the club's cover.
--   3. Anything else (a duel, a note, a series, a nomination) wears your own cover if the
--      book is in your library, and the catalog's if not.
--
-- How to ask:
--   * From a row that ties a reader or a club to a book, embed `book:shown_book(...)` in
--     place of `book:books(...)`. It is the same book row with cover_url already right.
--     This is where a copy's other values (its pages, series, genre) can join the cover
--     later: the book as its reader has it, in one place.
--   * For a book on its own, select `cover_url:shown_cover` (rule 3). It looks your copy
--     up for each row, so it is for a handful of books, not a catalog list.
--   * In SQL, public.cover_for(book, reader).
--
-- Everything here runs with the caller's rights, so a reader's pick shows only to people
-- who may see their shelf, as the hand-written swaps did. The shown_book functions set no
-- search_path on purpose: with one, Postgres cannot fold them into the query that embeds
-- them, and a 250-book library took four times as long. Every name in them is
-- schema-qualified instead.

-- The cover p_reader shows for a book: their pick, else the catalog's.
create function public.cover_for(p_book uuid, p_reader uuid default auth.uid())
returns text
language sql
stable
as $$
  select coalesce(
    (select ub.cover_url from public.user_books ub where ub.user_id = p_reader and ub.book_id = p_book),
    (select b.cover_url from public.books b where b.id = p_book)
  );
$$;

-- Rule 3: a book on its own. `select=cover_url:shown_cover`.
create function public.shown_cover(public.books)
returns text
language sql
stable
as $$
  select coalesce(
    (select ub.cover_url from public.user_books ub where ub.user_id = auth.uid() and ub.book_id = $1.id),
    $1.cover_url
  );
$$;

-- Rule 1, your own or a friend's copy: the row carries the pick itself.
create function public.shown_book(public.user_books)
returns setof public.books
rows 1
language sql
stable
as $$
  select shown.*
  from public.books b
  cross join lateral pg_catalog.jsonb_populate_record(
    b, pg_catalog.jsonb_build_object('cover_url', coalesce($1.cover_url, b.cover_url))
  ) shown
  where b.id = $1.book_id;
$$;

-- Rule 2: the book as its club shows it.
create function public.shown_book(public.club_books)
returns setof public.books
rows 1
language sql
stable
as $$
  select shown.*
  from public.books b
  cross join lateral pg_catalog.jsonb_populate_record(
    b, pg_catalog.jsonb_build_object('cover_url', coalesce($1.cover_url, b.cover_url))
  ) shown
  where b.id = $1.book_id;
$$;

-- Rule 1, rows that name a reader and a book: the reader's copy is looked up.
create function public.shown_book(public.progress_events)
returns setof public.books
rows 1
language sql
stable
as $$
  select shown.*
  from public.books b
  left join public.user_books ub on ub.user_id = $1.user_id and ub.book_id = b.id
  cross join lateral pg_catalog.jsonb_populate_record(
    b, pg_catalog.jsonb_build_object('cover_url', coalesce(ub.cover_url, b.cover_url))
  ) shown
  where b.id = $1.book_id;
$$;

create function public.shown_book(public.reading_presence)
returns setof public.books
rows 1
language sql
stable
as $$
  select shown.*
  from public.books b
  left join public.user_books ub on ub.user_id = $1.user_id and ub.book_id = b.id
  cross join lateral pg_catalog.jsonb_populate_record(
    b, pg_catalog.jsonb_build_object('cover_url', coalesce(ub.cover_url, b.cover_url))
  ) shown
  where b.id = $1.book_id;
$$;

create function public.shown_book(public.quotes)
returns setof public.books
rows 1
language sql
stable
as $$
  select shown.*
  from public.books b
  left join public.user_books ub on ub.user_id = $1.user_id and ub.book_id = b.id
  cross join lateral pg_catalog.jsonb_populate_record(
    b, pg_catalog.jsonb_build_object('cover_url', coalesce(ub.cover_url, b.cover_url))
  ) shown
  where b.id = $1.book_id;
$$;

create function public.shown_book(public.top_books)
returns setof public.books
rows 1
language sql
stable
as $$
  select shown.*
  from public.books b
  left join public.user_books ub on ub.user_id = $1.user_id and ub.book_id = b.id
  cross join lateral pg_catalog.jsonb_populate_record(
    b, pg_catalog.jsonb_build_object('cover_url', coalesce(ub.cover_url, b.cover_url))
  ) shown
  where b.id = $1.book_id;
$$;

revoke all on function public.cover_for(uuid, uuid) from public, anon;
revoke all on function public.shown_cover(public.books) from public, anon;
revoke all on function public.shown_book(public.user_books) from public, anon;
revoke all on function public.shown_book(public.club_books) from public, anon;
revoke all on function public.shown_book(public.progress_events) from public, anon;
revoke all on function public.shown_book(public.reading_presence) from public, anon;
revoke all on function public.shown_book(public.quotes) from public, anon;
revoke all on function public.shown_book(public.top_books) from public, anon;
grant execute on function public.cover_for(uuid, uuid) to authenticated, service_role;
grant execute on function public.shown_cover(public.books) to authenticated, service_role;
grant execute on function public.shown_book(public.user_books) to authenticated, service_role;
grant execute on function public.shown_book(public.club_books) to authenticated, service_role;
grant execute on function public.shown_book(public.progress_events) to authenticated, service_role;
grant execute on function public.shown_book(public.reading_presence) to authenticated, service_role;
grant execute on function public.shown_book(public.quotes) to authenticated, service_role;
grant execute on function public.shown_book(public.top_books) to authenticated, service_role;

-- Notes between friends showed the catalog's cover. Rule 3: your own, when you have the book.
create or replace function public.sent_friend_notes(p_book uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(note order by created_at desc), '[]'::jsonb)
  from (
    select f.created_at,
      jsonb_build_object(
        'id', f.id,
        'kind', f.kind,
        'percent', f.percent,
        'body', f.body,
        'created_at', f.created_at,
        'reached_at', case when v.open then f.reached_at end,
        'outcome', case when v.open and f.outcome = 'added' then f.outcome end,
        'author', jsonb_build_object('id', a.id, 'username', a.username, 'display_name', a.display_name, 'avatar_url', a.avatar_url),
        'recipient', jsonb_build_object('id', r.id, 'username', r.username, 'display_name', r.display_name, 'avatar_url', r.avatar_url),
        'book', jsonb_build_object('id', b.id, 'title', b.title, 'authors', b.authors, 'cover_url', public.cover_for(b.id, auth.uid()))
      ) as note
    from public.friend_notes f
    join public.profiles a on a.id = f.author_id
    join public.profiles r on r.id = f.recipient_id
    join public.books b on b.id = f.book_id
    cross join lateral (
      select app.reader_visible_to(f.author_id, f.recipient_id)
        or app.shares_buddy_read(f.author_id, f.recipient_id, f.book_id) as open
    ) v
    where f.author_id = auth.uid()
      and not app.is_blocked_pair(f.author_id, f.recipient_id)
      and (p_book is null or f.book_id = p_book)
    order by f.created_at desc
    limit 100
  ) sent;
$$;

create or replace function public.waiting_notes(p_book uuid default null)
returns table (
  id uuid, created_at timestamptz, percent numeric,
  book_id uuid, book_title text, book_authors text[], book_cover_url text,
  author_id uuid, author_username text, author_display_name text, author_avatar_url text
)
language sql
stable
security definer
set search_path = ''
as $$
  select f.id, f.created_at, f.percent, b.id, b.title, b.authors, public.cover_for(b.id, auth.uid()),
    p.id, p.username::text, p.display_name, p.avatar_url
  from public.friend_notes f
  join public.books b on b.id = f.book_id
  join public.profiles p on p.id = f.author_id
  where f.recipient_id = auth.uid() and f.kind = 'spot' and f.reached_at is null
    and not app.is_blocked_pair(f.author_id, f.recipient_id)
    and f.percent > coalesce((select mp.pos from app.my_book_positions() mp where mp.k = app.book_key(f.book_id)), -1)
    and (p_book is null or f.book_id = p_book or app.book_key(f.book_id) = app.book_key(p_book))
  order by f.created_at desc
  limit 200;
$$;
