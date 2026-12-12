-- Discover: book suggestions in the Library tab.
--
-- * books.subjects: a few genre slugs per book, mapped from Open Library's subjects by the
--   website (src/domain/genres.ts). They steer "Because you loved ..." and will feed the
--   Explorer achievement.
-- * discovery_dismissals: "Not for me" taps, so a suggestion never comes back.
-- * friends_loved(): books your friends and clubmates rated 4 stars or more that you
--   haven't shelved. Only readers whose shelf you can already see (app.can_see_reader).
-- * club_wants(): wishlist overlaps in your clubs (2+ members want it) you don't have.
-- * book_reader_stats(): an app-wide rating and mood summary for one book. Numbers only,
--   and no average until 3 people have rated it, so no single private rating shows.

-- ---------------------------------------------------------------------------
-- Genres on books
-- ---------------------------------------------------------------------------

-- Keep in step with GENRES in src/domain/genres.ts.
create function app.genre_slugs()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array[
    'fantasy', 'science-fiction', 'dystopian', 'romance', 'mystery', 'thriller', 'horror',
    'historical-fiction', 'literary-fiction', 'classics', 'adventure', 'young-adult', 'children',
    'graphic-novels', 'short-stories', 'poetry', 'humor', 'biography', 'memoir', 'history',
    'true-crime', 'science', 'psychology', 'philosophy', 'self-help', 'business', 'politics',
    'religion', 'nature', 'travel', 'cooking', 'plays'
  ]::text[];
$$;

alter table public.books
  add column subjects text[] not null default '{}',
  -- When the website last looked the subjects up (also when it found none), so it
  -- doesn't ask Open Library again on every visit.
  add column subjects_checked_at timestamptz,
  add constraint books_subjects check (cardinality(subjects) <= 6 and subjects <@ app.genre_slugs());

-- Any signed-in reader's visit can fill in a book's genres, once. Only known slugs are
-- accepted, so the worst a caller can do is label a book with the wrong genre from the list.
create function public.set_book_subjects(p_book uuid, p_subjects text[])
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
    and auth.uid() is not null
    and subjects_checked_at is null;
$$;

revoke execute on function public.set_book_subjects(uuid, text[]) from public, anon;
grant execute on function public.set_book_subjects(uuid, text[]) to authenticated;

-- ---------------------------------------------------------------------------
-- "Not for me"
-- ---------------------------------------------------------------------------

create table public.discovery_dismissals (
  user_id uuid not null references public.profiles (id) on delete cascade default auth.uid(),
  -- 'ol:OL45804W' (an Open Library work), else 'tx:<title key>' (app.book_title_key).
  item_key text not null,
  title text,
  authors text[] not null default '{}',
  created_at timestamptz not null default now(),
  primary key (user_id, item_key),
  constraint discovery_dismissals_key check (item_key ~ '^(ol|tx):' and char_length(item_key) <= 300),
  constraint discovery_dismissals_title check (title is null or char_length(title) <= 500),
  constraint discovery_dismissals_authors check (cardinality(authors) <= 10)
);

alter table public.discovery_dismissals enable row level security;

create policy discovery_dismissals_select_own on public.discovery_dismissals for select to authenticated
  using (user_id = auth.uid());
create policy discovery_dismissals_insert_own on public.discovery_dismissals for insert to authenticated
  with check (user_id = auth.uid());
create policy discovery_dismissals_delete_own on public.discovery_dismissals for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, delete on public.discovery_dismissals to authenticated;
grant all on public.discovery_dismissals to service_role;

-- One key per book across editions: the Open Library work, else title + first author.
create function app.book_match_key(p_open_library_id text, p_title text, p_authors text[])
returns text
language sql
immutable
set search_path = ''
as $$
  select coalesce(app.book_work_key(p_open_library_id), 'tx:' || app.book_title_key(p_title, p_authors));
$$;

-- Every key the signed-in reader already has: their shelf (any status) and their
-- "Not for me" list. Suggestions skip all of them.
create function app.my_known_keys()
returns table (k text)
language sql
stable
security definer
set search_path = ''
as $$
  select app.book_work_key(b.open_library_id)
  from public.user_books ub join public.books b on b.id = ub.book_id
  where ub.user_id = auth.uid() and b.open_library_id is not null
  union
  select 'tx:' || app.book_title_key(b.title, b.authors)
  from public.user_books ub join public.books b on b.id = ub.book_id
  where ub.user_id = auth.uid()
  union
  select d.item_key from public.discovery_dismissals d where d.user_id = auth.uid();
$$;

revoke execute on function app.my_known_keys() from public, anon;
grant execute on function app.my_known_keys() to authenticated;

-- ---------------------------------------------------------------------------
-- From your people
-- ---------------------------------------------------------------------------

create function public.friends_loved(p_limit int default 20)
returns table (
  match_key text,
  book_id uuid,
  title text,
  authors text[],
  cover_url text,
  page_count int,
  isbn13 text,
  open_library_id text,
  subjects text[],
  lovers jsonb,
  lover_count int,
  average_rating numeric,
  moods text[]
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
      from public.user_books ub
      join public.books b on b.id = ub.book_id
      where ub.user_id <> auth.uid()
        and ub.rating >= 8
        -- Your people: friends and clubmates, and only if their shelf is visible to you.
        and (app.are_friends(auth.uid(), ub.user_id) or app.shares_club(auth.uid(), ub.user_id))
        and ub.user_id in (select app.visible_readers())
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

revoke execute on function public.friends_loved(int) from public, anon;
grant execute on function public.friends_loved(int) to authenticated;

-- ---------------------------------------------------------------------------
-- Your clubs want these
-- ---------------------------------------------------------------------------

create function public.club_wants(p_limit int default 20)
returns table (
  match_key text,
  book_id uuid,
  title text,
  authors text[],
  cover_url text,
  page_count int,
  isbn13 text,
  open_library_id text,
  club_id uuid,
  club_name text,
  wanted_count int
)
language sql
stable
security invoker
set search_path = ''
as $$
  with mine as (select k from app.my_known_keys() where k is not null),
  wants as (
    select o.match_key, o.book_id, o.wanted_count, c.id as club_id, c.name as club_name,
      row_number() over (partition by o.match_key order by o.wanted_count desc, c.name) as pick
    from public.club_memberships m
    join public.clubs c on c.id = m.club_id
    cross join lateral public.club_wishlist_overlap(m.club_id, 50) o
    where m.user_id = auth.uid()
      and not o.in_club
  )
  select o.match_key, b.id, b.title, b.authors, b.cover_url, b.page_count, b.isbn13, b.open_library_id,
    o.club_id, o.club_name, o.wanted_count
  from wants o
  join public.books b on b.id = o.book_id
  where o.pick = 1
    and o.match_key not in (select k from mine)
    and ('tx:' || app.book_title_key(b.title, b.authors)) not in (select k from mine)
  order by o.wanted_count desc, b.title
  limit greatest(1, least(coalesce(p_limit, 20), 60));
$$;

revoke execute on function public.club_wants(int) from public, anon;
grant execute on function public.club_wants(int) to authenticated;

-- ---------------------------------------------------------------------------
-- What Aurora readers say about a book
-- ---------------------------------------------------------------------------

create function public.book_reader_stats(p_book uuid)
returns table (
  ratings_count int,
  average_rating numeric,
  readers int,
  moods text[],
  pace text
)
language sql
stable
security definer
set search_path = ''
as $$
  with target as (
    select app.book_match_key(b.open_library_id, b.title, b.authors) as k
    from public.books b where b.id = p_book
  ),
  editions as (
    select b.id from public.books b, target t
    where b.id = p_book
      or app.book_match_key(b.open_library_id, b.title, b.authors) = t.k
  ),
  rows as (
    select ub.* from public.user_books ub
    where ub.book_id in (select id from editions)
      and ub.status <> 'want_to_read'
  ),
  rated as (select rating from rows where rating is not null),
  mood_counts as (
    select m, count(*) as c from rows, unnest(rows.moods) as m group by m having count(*) >= 2
  ),
  pace_counts as (
    select pace, count(*) as c from rows where pace is not null group by pace having count(*) >= 2
  )
  select
    (select count(*)::int from rated),
    case when (select count(*) from rated) >= 3 then (select round(avg(rating) / 2.0, 1) from rated) end,
    (select count(distinct user_id)::int from rows),
    coalesce((select array_agg(m order by c desc, m) from (select * from mood_counts order by c desc, m limit 3) x), '{}'),
    (select pace::text from pace_counts order by c desc, pace limit 1)
  where auth.uid() is not null;
$$;

revoke execute on function public.book_reader_stats(uuid) from public, anon;
grant execute on function public.book_reader_stats(uuid) to authenticated;
