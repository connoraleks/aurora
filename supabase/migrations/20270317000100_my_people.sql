-- One answer to "whose books may I be shown", for the functions that read past the tables'
-- own rules.
--
-- A reader's copies are guarded by the select rule on user_books: yours, or a copy that
-- isn't private whose reader lets you see their shelf (app.visible_readers()). Screens that
-- read the table directly get that rule for free. A function that runs with the owner's
-- rights does not, so it has to ask, and four of them (who else has this book, books your
-- people loved, who wants or loved a book, friends' quotes on a book) each spelled the same
-- four conditions out by hand: not you, not private, a friend or a clubmate, and their
-- shelf is open to you. A fifth copy of that paragraph is one forgotten line away from
-- showing a private book.
--
-- Two helpers hold it now:
--   * app.my_people(): the friends and clubmates whose shelves you may see. Not you, and
--     not a stranger who shares with everyone.
--   * app.shared_copies(): their copies you may be shown, which is every copy of theirs
--     that isn't private.
--
-- A new function that shows other readers' books reads app.shared_copies() in place of
-- public.user_books. For one named reader the existing app.can_see_reader(reader) still
-- applies, with `not ub.private` (or app.keeps_private(reader, book) from another table).
-- supabase/tests/who-may-see.test.ts plays a friend of a reader with private books and of
-- one with a hidden shelf, calls every table and read-only function, and fails if any of
-- them names one of those books; it also lists every owner's-rights function that reads
-- user_books with its reason, so a new one cannot slip in unexamined.
--
-- Nothing a reader sees changes: the same people, the same copies.

create function app.my_people()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  with candidates as (
    select case when f.requester_id = auth.uid() then f.addressee_id else f.requester_id end as id
    from public.friendships f
    where f.status = 'accepted' and auth.uid() in (f.requester_id, f.addressee_id)
    union
    select m2.user_id
    from public.club_memberships m1
    join public.club_memberships m2 on m2.club_id = m1.club_id
    where m1.user_id = auth.uid()
  )
  -- Blocks and each reader's own shelf setting still decide, one reader at a time.
  select c.id from candidates c
  where c.id is not null and c.id <> auth.uid() and app.can_see_reader(c.id);
$$;

revoke execute on function app.my_people() from public, anon;
grant execute on function app.my_people() to authenticated;

-- No search_path and the caller's rights, on purpose: that is what lets Postgres fold it
-- into the query that reads it, as if the function had read the table itself (a filter on
-- one book still uses that book's index). Every name in it is schema-qualified instead.
-- Only functions that run with the owner's rights call it; nobody else is granted it, and
-- if someone were, the table's own rule would still apply to them.
create function app.shared_copies()
returns setof public.user_books
language sql
stable
as $$
  select ub.*
  from public.user_books ub
  where not ub.private and ub.user_id in (select app.my_people());
$$;

revoke execute on function app.shared_copies() from public, anon, authenticated;

-- Who else has this book.
create or replace function public.book_people(p_book uuid)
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
    from app.shared_copies() ub
  ),
  rows as (
    select distinct on (m.user_id) m.*
    from mine m
    join public.books b on b.id = m.book_id
    where m.book_id = p_book
       or app.book_match_key(b.open_library_id, b.title, b.authors) = (select k from target)
    -- One row per person: the copy they have got furthest with.
    order by m.user_id, (m.status = 'finished') desc, m.progress_percent desc, m.updated_at desc
  ),
  me as (
    select coalesce(app.reader_position(auth.uid(), p_book), 0) >= 100 as finished
  )
  select r.user_id, p.username, p.display_name, p.avatar_url, r.status,
    case when r.status = 'finished' then 100 else r.progress_percent end,
    r.format,
    case
      when r.rating is not null and not (select finished from me) and app.shares_buddy_read(auth.uid(), r.user_id, p_book) then null
      else r.rating::int
    end,
    app.are_friends(auth.uid(), r.user_id), r.updated_at
  from rows r
  join public.profiles p on p.id = r.user_id
  order by r.updated_at desc
  limit 60;
$$;

-- Books your people loved.
create or replace function public.friends_loved(p_limit integer default 20)
returns table (
  match_key text, book_id uuid, title text, authors text[], cover_url text, page_count integer,
  isbn13 text, open_library_id text, subjects text[], lovers jsonb, lover_count integer,
  average_rating numeric, moods text[]
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  if auth.uid() is null then
    return;
  end if;
  return query
    with mine as (
      select k from app.my_known_keys() where k is not null
    ),
    loves as (
      select ub.user_id, ub.book_id, ub.rating, ub.moods, coalesce(ub.reviewed_at, ub.updated_at) as at,
        app.book_match_key(b.open_library_id, b.title, b.authors) as k,
        'tx:' || app.book_title_key(b.title, b.authors) as tk
      from app.shared_copies() ub
      join public.books b on b.id = ub.book_id
      where ub.rating >= 8
    ),
    -- Skip what the reader has or turned down; an edition without a work id still
    -- matches their copy by title.
    fresh as (
      select l.* from loves l
      where l.k not in (select k from mine) and l.tk not in (select k from mine)
    ),
    grouped as (
      select f.k,
        (array_agg(f.book_id order by f.rating desc, f.at desc))[1] as book_id,
        count(distinct f.user_id)::int as n,
        round(avg(f.rating) / 2.0, 1) as avg_stars,
        max(f.at) as latest,
        jsonb_agg(jsonb_build_object(
          'username', p.username, 'display_name', p.display_name, 'avatar_url', p.avatar_url,
          'rating', f.rating
        ) order by f.rating desc, f.at desc) as lovers
      from fresh f
      join public.profiles p on p.id = f.user_id
      group by f.k
    ),
    mood_counts as (
      select f.k, m, count(*) as c
      from fresh f, unnest(f.moods) as m
      group by f.k, m
    )
    select g.k, b.id, b.title, b.authors, b.cover_url, b.page_count, b.isbn13, b.open_library_id, b.subjects,
      g.lovers, g.n, g.avg_stars,
      coalesce((select array_agg(mc.m order by mc.c desc, mc.m) from (
        select * from mood_counts where mood_counts.k = g.k order by c desc, m limit 3
      ) mc), '{}')
    from grouped g
    join public.books b on b.id = g.book_id
    order by g.n desc, g.avg_stars desc, g.latest desc
    limit greatest(1, least(coalesce(p_limit, 20), 60));
end;
$$;

-- Who wants or loved a book, for suggestions.
create or replace function public.people_signals()
returns table (match_key text, title_key text, wants jsonb, loved jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  with rows as (
    select ub.user_id, ub.status, ub.rating,
      app.book_match_key(b.open_library_id, b.title, b.authors) as k,
      'tx:' || app.book_title_key(b.title, b.authors) as tk
    from app.shared_copies() ub
    join public.books b on b.id = ub.book_id
    where ub.status = 'want_to_read' or ub.rating >= 8
  )
  select r.k, min(r.tk),
    coalesce(jsonb_agg(distinct jsonb_build_object('username', p.username, 'display_name', p.display_name))
      filter (where r.status = 'want_to_read'), '[]'),
    coalesce(jsonb_agg(distinct jsonb_build_object('username', p.username, 'display_name', p.display_name, 'rating', r.rating))
      filter (where r.rating >= 8), '[]')
  from rows r
  join public.profiles p on p.id = r.user_id
  group by r.k
  limit 2000;
$$;

-- Friends' quotes on a book's page: never from a copy its reader keeps private.
create or replace function public.book_quotes(p_book uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with target as (
    select app.book_key(p_book) as k
  ),
  pos as (
    select (select p.pos from app.my_book_positions() p where p.k = (select k from target)) as pos
  ),
  -- The reader, and the friends and clubmates whose shelves they can see.
  people as (
    select auth.uid() as id
    union
    select app.my_people()
  ),
  theirs as (
    select q.* from public.quotes q
    where auth.uid() is not null
      and q.user_id in (select id from people)
      and (q.user_id = auth.uid() or q.visibility = 'shelf')
  ),
  -- Which of the books they quoted are this book (any edition): one key per book, not per quote.
  editions as (
    select d.book_id from (select distinct t.book_id from theirs t) d
    where d.book_id = p_book or app.book_key(d.book_id) = (select k from target)
  ),
  found as (
    select t.*, t.user_id = auth.uid() as mine
    from theirs t
    where t.book_id in (select book_id from editions)
      -- A shared quote from a book its reader keeps private is theirs alone.
      and (t.user_id = auth.uid() or not app.keeps_private(t.user_id, t.book_id))
  ),
  shown as (
    select f.* from found f, pos where f.mine or f.percent <= coalesce(pos.pos, 100)
  ),
  locked as (
    select f.percent from found f, pos where not f.mine and f.percent > coalesce(pos.pos, 100)
  )
  select jsonb_build_object(
    'viewer', case when (select pos from pos) is null then 'not_started' else 'reading' end,
    'locked_count', (select count(*) from locked),
    'next_locked_percent', (select min(percent) from locked),
    'quotes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id,
        'user_id', o.user_id,
        'username', p.username,
        'display_name', p.display_name,
        'avatar_url', p.avatar_url,
        'book_id', o.book_id,
        'body', o.body,
        'note', o.note,
        'percent', o.percent,
        'place_label', o.place_label,
        'visibility', o.visibility,
        'pinned', o.pinned_at is not null,
        'source', o.source,
        'created_at', o.created_at,
        'mine', o.mine,
        'covered', not o.mine and (select pos from pos) is null
      ) order by o.mine desc, o.percent nulls last, o.created_at)
      from (select * from shown order by mine desc, percent nulls last, created_at limit 200) o
      join public.profiles p on p.id = o.user_id
    ), '[]'::jsonb)
  );
$$;
