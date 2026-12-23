-- One entry per book (thread "Stop duplicate books in our libraries", 2026-12-23).
--
-- Connor and Sean each had "The 7½ Deaths of Evelyn Hardcastle", on two different rows of
-- books. upsert_book() and import_book() only recognized a book by its exact ids (ISBN, Open
-- Library, Google, Goodreads, Hardcover, Audible), so another edition, a second Open Library
-- record or an EPUB with no ids made the same book again, and its readers never met.
--
--   * Adding a book now also looks for it by title and author. The rules lean toward leaving
--     books apart: joining two different books is worse than missing a pair.
--   * Entries that are already split are joined. Nothing is deleted: the joined row stays as a
--     pointer (merged_into), so its ids and old links lead to the entry that was kept, and
--     app.book_joins remembers what moved so a join can be taken back.
--   * A nightly pass joins pairs that only become recognizable later (a title repaired after
--     an import, an author filled in).
--   * "Wrong book" on an import works again: it inserted into books directly, which readers
--     have not been allowed to do since 20270125000100.

-- ---------------------------------------------------------------------------
-- Reading a title
-- ---------------------------------------------------------------------------

-- "7½" and "7 ½" -> "7 1/2 ". Nothing else in the text changes.
create function app.spell_fractions(p_text text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case when p_text ~ '[¼-¾⅐-⅞]' then
    regexp_replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(p_text,
      '½', ' 1/2 '), '¼', ' 1/4 '), '¾', ' 3/4 '), '⅓', ' 1/3 '), '⅔', ' 2/3 '), '⅛', ' 1/8 '), '⅜', ' 3/8 '), '⅝', ' 5/8 '), '⅞', ' 7/8 '), '\s+', ' ', 'g')
    else p_text end;
$$;

-- Lowercase words only: accents, apostrophes and punctuation gone, "&" as "and", and "7½",
-- "7 ½" and "7 1/2" all "7 1 2".
create function app.plain_words(p_text text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select btrim(regexp_replace(
    replace(
      regexp_replace(
        lower(regexp_replace(
          normalize(app.spell_fractions(coalesce(p_text, '')), nfkd),
          '[\u0300-\u036f]', '', 'g')),
        '[''’‘ʼ`´]', '', 'g'),
      '&', ' and '),
    '[^[:alnum:]]+', ' ', 'g'));
$$;

create type app.title_parts as (
  -- The title itself: "hobbit".
  main text,
  -- Its subtitle, or '' when there is none or it says nothing ("A Novel").
  sub text,
  -- Its number in a series, when the title gives one ("Dune Messiah (Dune #2)").
  num text,
  -- What makes it another work under the same name: "graphic novel", "boxed set", "volume 2".
  other text
);

create function app.book_title_parts(p_title text, p_subtitle text default null)
returns app.title_parts
language plpgsql
immutable
parallel safe
set search_path = ''
as $$
declare
  v_parts app.title_parts;
  v_rest text := btrim(coalesce(p_title, ''));
  v_all text := concat_ws(' ', p_title, p_subtitle);
  v_sub text;
begin
  v_parts.num := substring(lower(v_all) from '(?:#\s*|\m(?:book|bk)\.?\s+)(\d+(?:\.\d+)?|one|two|three|four|five|six|seven|eight|nine|ten)\M');
  if v_parts.num ~ '^[a-z]' then
    v_parts.num := array_position(array['one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten'], v_parts.num)::text;
  end if;

  select coalesce(string_agg(distinct m[1], ' ' order by m[1]), '') into v_parts.other
  from regexp_matches(
    app.plain_words(v_all),
    '\m(dramati[sz]ed|dramati[sz]ation|abridged|adapted|adaptation|box set|boxed set|boxset|graphic novel|manga|comics?|omnibus|collection|collected|trilogy|companion|guide|workbook|summary|analysis|screenplay|playscript|coloring|journal|sampler|excerpt|preview|young readers|volumes? \w+|vol \w+|parts? (?:\d+|one|two|three|four|five|i+|iv|v)|phase|books \d+)\M',
    'g') m;
  -- "Works (Dirk Gently / The Long Dark Tea-Time)": several books in one.
  if v_all ~ '\s/\s' then
    v_parts.other := v_parts.other || ' several';
  end if;
  -- "Dungeon Crawler Carl: Book 2": the number is all that tells it from the first one.
  if v_parts.num <> '1' and v_all ~* '(:|\(|\[|\s[-–—])\s*(book|bk)\.?\s+(\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s*([)\]]|$)' then
    v_parts.other := v_parts.other || ' book ' || v_parts.num;
  end if;

  v_rest := regexp_replace(v_rest, '\s*[(\[][^)\]]*[)\]]?', ' ', 'g');
  -- "The Hobbit, or There and Back Again", "Frankenstein; or, The Modern Prometheus".
  v_rest := regexp_replace(v_rest, '\s*[,;:]\s*or,?\s.*$', '', 'i');
  v_parts.main := app.plain_words((regexp_match(v_rest, '^(.*?)(?::\s|\s[-–—]\s|;\s|$)'))[1]);
  v_sub := concat_ws(' ', (regexp_match(v_rest, '^.*?(?::\s|\s[-–—]\s|;\s)(.*)$'))[1], p_subtitle);
  if v_parts.main = '' then
    v_parts.main := app.plain_words(p_title);
  end if;
  v_parts.main := coalesce(nullif(regexp_replace(v_parts.main, '^(the|a|an)\s+', ''), ''), v_parts.main);

  v_sub := app.plain_words(regexp_replace(v_sub, '\s*[(\[][^)\]]*[)\]]?', ' ', 'g'));
  if v_sub ~ '^(a|an|the)( \w+){0,2} (novel|novella|memoir|thriller|mystery|romance)( of .*)?$'
     or v_sub ~ '^(novel|novela|roman|unabridged|a novel)$'
     or v_sub ~ '\m(edition|movie tie in)$'
     or v_sub ~ '^(.* )?(book|bk) (\d+|one|two|three|four|five|six|seven|eight|nine|ten)( (of|in) .*)?$' then
    v_sub := '';
  end if;
  v_parts.sub := regexp_replace(v_sub, '^(the|a|an)\s+', '');
  return v_parts;
end;
$$;

-- What the lookup is indexed by.
create function app.book_main_key(p_title text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$ select (app.book_title_parts(p_title)).main $$;

-- "Rowling, J.K - Harry Potter 03 - Harry Potter and the Goblet of Fire" is a file name: keep
-- the last part when the first one is the author.
create function app.tidy_book_title(p_title text, p_authors text[])
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_title text := btrim(p_title);
  v_pieces text[] := regexp_split_to_array(v_title, '\s+-\s+');
begin
  if cardinality(v_pieces) >= 2
     and app.same_author(v_pieces[1:1], p_authors)
     and btrim(v_pieces[cardinality(v_pieces)]) <> '' then
    return btrim(v_pieces[cardinality(v_pieces)]);
  end if;
  return v_title;
end;
$$;

-- The key lists and suggestions compare titles by ("nameofthewind|rothfuss"): "½" is "1/2"
-- there too. bookTitleKey() in src/domain/discovery.ts follows the same rules.
create or replace function app.book_title_key(p_title text, p_authors text[])
returns text
language sql
immutable
set search_path = ''
as $$
  select
    regexp_replace(
      regexp_replace(
        -- Drop a subtitle or series note: "Title: Subtitle", "Title (Series #1)".
        regexp_replace(lower(btrim(app.spell_fractions(coalesce(p_title, '')))), '\s*[:(\[].*$', ''),
        '^(the|a|an)\s+', ''),
      '[^[:alnum:]]+', '', 'g')
    || '|' ||
    regexp_replace(
      lower(case
        -- "Rothfuss, Patrick" or "Patrick Rothfuss": keep the surname.
        when p_authors[1] like '%,%' then split_part(p_authors[1], ',', 1)
        else regexp_replace(btrim(coalesce(p_authors[1], '')), '^.*\s', '')
      end),
      '[^[:alnum:]]+', '', 'g');
$$;

-- ---------------------------------------------------------------------------
-- Is it the same book?
-- ---------------------------------------------------------------------------

-- "Rowling, J.K." and "by J. K. Rowling; illustrations by Mary GrandPré" -> {j,k,rowling}
create function app.author_words(p_author text)
returns text[]
language sql
immutable
parallel safe
set search_path = ''
as $$
  select array_remove(string_to_array(regexp_replace(app.plain_words(
    case when a like '%,%' then split_part(a, ',', 2) || ' ' || split_part(a, ',', 1) else a end
  ), '\s+(jr|sr|phd|md|ii|iii)$', ''), ' '), '')
  from (select regexp_replace(split_part(split_part(coalesce(p_author, ''), ';', 1), '(', 1), '^\s*by\s+', '', 'i') as a) x;
$$;

create function app.same_name(p_a text, p_b text)
returns boolean
language plpgsql
immutable
parallel safe
set search_path = ''
as $$
declare
  a text[] := app.author_words(p_a);
  b text[] := app.author_words(p_b);
  na int := cardinality(a);
  nb int := cardinality(b);
begin
  if na = 0 or nb = 0 then
    return false;
  end if;
  -- "Cixin Liu" and "Liu Cixin".
  if a @> b and b @> a then
    return true;
  end if;
  if a[na] <> b[nb] or na = 1 or nb = 1 then
    return false;
  end if;
  -- One surname: the first names agree as far as both are written out.
  return left(a[1], 1) = left(b[1], 1)
    and (char_length(a[1]) <= 2 or char_length(b[1]) <= 2 or a[1] = b[1]);
end;
$$;

-- The first author of one is among the authors of the other.
create function app.same_author(p_a text[], p_b text[])
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select exists (select 1 from unnest(p_b) x where app.same_name(p_a[1], x))
      or exists (select 1 from unnest(p_a) x where app.same_name(x, p_b[1]));
$$;

-- 'same', 'maybe' (only one of them has a subtitle, and their lengths agree) or 'different'.
create function app.compare_books(
  p_title_a text, p_subtitle_a text, p_authors_a text[], p_pages_a int,
  p_title_b text, p_subtitle_b text, p_authors_b text[], p_pages_b int
)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  a app.title_parts := app.book_title_parts(p_title_a, p_subtitle_a);
  b app.title_parts := app.book_title_parts(p_title_b, p_subtitle_b);
  v_maybe boolean := (a.sub = '') <> (b.sub = '');
  v_apart numeric;
begin
  if a.main = '' or a.main <> b.main or a.other <> b.other or a.num <> b.num then
    return 'different';
  end if;
  -- Names many different books share.
  if a.main ~ '^((selected|collected|complete) )?(works|poems|poetry|stories|short stories|plays|novels|letters|essays|untitled|unknown)$' then
    return 'different';
  end if;
  if a.sub <> '' and b.sub <> '' and a.sub <> b.sub
     and not starts_with(a.sub, b.sub || ' ') and not starts_with(b.sub, a.sub || ' ') then
    return 'different';
  end if;
  if not app.same_author(p_authors_a, p_authors_b) then
    return 'different';
  end if;
  -- A short story and the novel it became, one book and the whole series. A tiny count is a
  -- catalog mistake (Evelyn Hardcastle had 1), so it says nothing.
  if p_pages_a >= 40 and p_pages_b >= 40 then
    v_apart := greatest(p_pages_a, p_pages_b)::numeric / least(p_pages_a, p_pages_b);
    if v_apart > (case when v_maybe then 1.6 else 2.2 end) then
      return 'different';
    end if;
  elsif v_maybe then
    -- "Mistborn" and "Mistborn: Secret History", with nothing else to go on.
    return 'different';
  end if;
  return case when v_maybe then 'maybe' else 'same' end;
end;
$$;

create index books_main_key_idx on public.books (app.book_main_key(title));
create index book_titles_main_key_idx on public.book_titles (app.book_main_key(title));

-- "Sapiens" is "Sapiens: A Brief History of Humankind", but "Mistborn" could be several
-- books: a missing subtitle only matches when no other one is known for the author's title.
create function app.one_subtitle(p_title text, p_authors text[], p_subtitle_a text, p_subtitle_b text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select count(distinct s) <= 1
  from (
    select nullif(p_subtitle_a, '') as s
    union all select nullif(p_subtitle_b, '')
    union all
    select nullif((app.book_title_parts(b.title, b.subtitle)).sub, '')
    from public.books b
    where app.book_main_key(b.title) = app.book_main_key(p_title) and app.same_author(b.authors, p_authors)
    union all
    select nullif((app.book_title_parts(t.title, t.subtitle)).sub, '')
    from public.book_titles t
    where app.book_main_key(t.title) = app.book_main_key(p_title) and app.same_author(t.authors, p_authors)
  ) subs;
$$;

-- ---------------------------------------------------------------------------
-- Joined entries
-- ---------------------------------------------------------------------------

alter table public.books add column merged_into uuid references public.books (id) on delete set null;
alter table public.books add constraint books_merged_elsewhere check (merged_into <> id);
create index books_merged_into_idx on public.books (merged_into) where merged_into is not null;
comment on column public.books.merged_into is 'This entry was joined into another one: use that one. Written by app.join_books().';

-- What each join moved, so it can be taken back. In app: nobody reads it through the API.
create table app.book_joins (
  id uuid primary key default gen_random_uuid(),
  kept_id uuid not null,
  joined_id uuid not null,
  reason text not null,
  -- Both rows as they were.
  kept_before jsonb not null,
  joined_before jsonb not null,
  -- {"user_books": [whole rows as they were], ...}
  moved jsonb not null default '{}'::jsonb,
  chapters_moved text[] not null default '{}',
  joined_at timestamptz not null default now(),
  undone_at timestamptz
);
alter table app.book_joins enable row level security;

-- Pairs somebody said are two books: never matched to each other again.
create table app.books_kept_apart (
  book_a uuid not null references public.books (id) on delete cascade,
  book_b uuid not null references public.books (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (book_a, book_b),
  check (book_a < book_b)
);
alter table app.books_kept_apart enable row level security;

-- A background lookup can't put a joined entry back into a series list.
create function app.joined_books_stay_out()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.series_name := null;
  new.series_slug := null;
  new.series_position := null;
  new.series_count := null;
  new.hardcover_series_id := null;
  return new;
end;
$$;
create trigger books_joined_stay_out before update on public.books
  for each row when (new.merged_into is not null) execute function app.joined_books_stay_out();

create function app.current_book(p_book uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select merged_into from public.books where id = p_book), p_book);
$$;

-- An app still showing the old entry can save against it: the row goes to the kept one. Named
-- to run before the tables' other triggers.
create function app.use_current_book()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.book_id is not null then
    new.book_id := app.current_book(new.book_id);
  end if;
  return new;
end;
$$;

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'user_books', 'club_books', 'round_nominations', 'top_books', 'quotes', 'annotations',
    'buddy_reads', 'duels', 'friend_notes', 'reading_presence'
  ] loop
    execute format(
      'create trigger a_current_book before insert or update of book_id on public.%I for each row execute function app.use_current_book()',
      v_table);
  end loop;
end;
$$;

-- The book's key for "readers of this book", whichever entry an old link names.
create or replace function app.book_key(p_book uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select app.book_match_key(b.open_library_id, b.title, b.authors) from public.books b where b.id = app.current_book(p_book);
$$;

-- Moving a row to the kept entry is not an edit: its dates stay, and the rules about whose
-- change it is don't apply. app.join_books() sets this for its own transaction.
create function app.joining_books()
returns boolean
language sql
stable
set search_path = ''
as $$ select coalesce(current_setting('app.joining_books', true), '') = 'on' $$;

create or replace function app.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and app.joining_books() then
    new.updated_at := old.updated_at;
  else
    new.updated_at := now();
  end if;
  return new;
end;
$$;

create or replace function app.quotes_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_was_pinned boolean := false;
begin
  if tg_op = 'UPDATE' and app.joining_books() then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    if (new.user_id, new.book_id, new.created_at, new.source)
       is distinct from (old.user_id, old.book_id, old.created_at, old.source) then
      raise exception 'cannot move a quote' using errcode = '42501';
    end if;
  elsif (select count(*) from public.quotes q where q.user_id = new.user_id and q.book_id = new.book_id) >= 100 then
    raise exception 'A book can have 100 quotes at most.' using errcode = '23514';
  end if;

  -- "Only me" takes a quote off the profile's favourites.
  if new.visibility = 'private' then
    new.pinned_at := null;
  end if;

  if new.pinned_at is not null then
    if tg_op = 'UPDATE' then
      v_was_pinned := old.pinned_at is not null;
    end if;
    if not v_was_pinned
       and (select count(*) from public.quotes q
            where q.user_id = new.user_id and q.pinned_at is not null and q.id <> new.id) >= 3 then
      raise exception 'Three quotes can be pinned. Unpin one first.' using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

create or replace function app.user_books_cover_to_clubs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and app.joining_books() then
    return null;
  end if;
  update public.club_books cb
  set cover_url = case when app.is_open_library_cover(new.cover_url) then new.cover_url end
  where cb.book_id = new.book_id
    and not cb.cover_chosen
    and exists (
      select 1 from public.club_memberships m
      where m.club_id = cb.club_id and m.user_id = new.user_id and m.role = 'owner'
    );
  return null;
end;
$$;

/**
 * Join p_joined into p_kept: every reader, club and note on it moves to the kept entry, which
 * takes the ids and details it was missing. False, and nothing changes, when that would need a
 * choice nobody made: a reader, club or vote that already has both.
 */
create function app.join_books(p_kept uuid, p_joined uuid, p_reason text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  k public.books;
  j public.books;
  v_join uuid;
  v_moved jsonb := '{}'::jsonb;
  v_rows jsonb;
  v_chapters text[];
  v_pages int;
  t record;
begin
  if p_kept is null or p_joined is null or p_kept = p_joined then
    return false;
  end if;
  perform 1 from public.books where id in (p_kept, p_joined) order by id for update;
  select * into k from public.books where id = p_kept;
  select * into j from public.books where id = p_joined;
  if k.id is null or j.id is null or k.merged_into is not null or j.merged_into is not null then
    return false;
  end if;
  if exists (select 1 from public.user_books a join public.user_books b on b.user_id = a.user_id where a.book_id = k.id and b.book_id = j.id)
     or exists (select 1 from public.club_books a join public.club_books b on b.club_id = a.club_id where a.book_id = k.id and b.book_id = j.id)
     or exists (select 1 from public.round_nominations a join public.round_nominations b on b.round_id = a.round_id where a.book_id = k.id and b.book_id = j.id)
     or exists (select 1 from public.top_books a join public.top_books b on b.user_id = a.user_id where a.book_id = k.id and b.book_id = j.id)
     or exists (
       select 1 from public.friend_notes a join public.friend_notes b
         on b.author_id = a.author_id and b.recipient_id = a.recipient_id and b.kind = a.kind
       where a.kind = 'recommend' and a.book_id = k.id and b.book_id = j.id
     ) then
    return false;
  end if;

  insert into app.book_joins (kept_id, joined_id, reason, kept_before, joined_before)
  values (k.id, j.id, p_reason, to_jsonb(k), to_jsonb(j))
  returning id into v_join;

  perform set_config('app.joining_books', 'on', true);

  -- A copy with no length or cover of its own showed the book's. Keep what its reader saw.
  v_pages := case when j.page_count >= 8 and j.page_count is distinct from k.page_count then j.page_count end;
  for t in
    select * from (values
      ('user_books', 'book_id'), ('progress_events', 'book_id'), ('club_books', 'book_id'),
      ('comments', 'book_id'), ('round_nominations', 'book_id'), ('book_rounds', 'winner_book_id'),
      ('reading_presence', 'book_id'), ('duels', 'book_id'), ('quotes', 'book_id'),
      ('annotations', 'book_id'), ('buddy_reads', 'book_id'), ('friend_notes', 'book_id'),
      ('top_books', 'book_id'), ('profile_pages', 'theme_book_id')
    ) as x(tab, col)
  loop
    execute format('select jsonb_agg(to_jsonb(r)) from public.%I r where r.%I = $1', t.tab, t.col) into v_rows using j.id;
    continue when v_rows is null;
    v_moved := v_moved || jsonb_build_object(t.tab, v_rows);
    if t.tab = 'user_books' then
      update public.user_books ub
      set book_id = k.id,
          cover_url = coalesce(ub.cover_url, case when j.cover_url is distinct from k.cover_url and app.is_open_library_cover(j.cover_url) then j.cover_url end),
          -- One page in all is a catalog mistake, never somebody's edition.
          total_pages = coalesce(case when ub.total_pages < 8 and k.comic_kind is null then null else ub.total_pages end, v_pages)
      where ub.book_id = j.id;
    else
      execute format('update public.%I set %I = $1 where %I = $2', t.tab, t.col, t.col) using k.id, j.id;
    end if;
  end loop;

  -- Chapter lists come over only where the kept entry has none.
  select coalesce(array_agg(distinct c.kind), '{}') into v_chapters
  from public.book_chapters c
  where c.book_id = j.id
    and not exists (select 1 from public.book_chapters x where x.book_id = k.id and x.kind = c.kind);
  update public.book_chapters set book_id = k.id where book_id = j.id and kind = any (v_chapters);

  -- An id the kept entry lacks moves over (each belongs to one row). The rest stay on the
  -- joined row, where they still lead to the kept one.
  update public.books set
    isbn13 = case when k.isbn13 is not null then isbn13 end,
    open_library_id = case when k.open_library_id is not null then open_library_id end,
    google_books_id = case when k.google_books_id is not null then google_books_id end,
    goodreads_id = case when k.goodreads_id is not null then goodreads_id end,
    hardcover_id = case when k.hardcover_id is not null then hardcover_id end,
    audible_asin = case when k.audible_asin is not null then audible_asin end,
    merged_into = k.id
  where id = j.id;
  update public.books set merged_into = k.id where merged_into = j.id;

  update public.books b set
    isbn13 = coalesce(b.isbn13, j.isbn13),
    open_library_id = coalesce(b.open_library_id, j.open_library_id),
    google_books_id = coalesce(b.google_books_id, j.google_books_id),
    goodreads_id = coalesce(b.goodreads_id, j.goodreads_id),
    hardcover_id = coalesce(b.hardcover_id, j.hardcover_id),
    audible_asin = coalesce(b.audible_asin, j.audible_asin),
    subtitle = coalesce(b.subtitle, j.subtitle),
    description = coalesce(b.description, j.description),
    description_source = case when b.description is null then j.description_source else b.description_source end,
    cover_url = coalesce(b.cover_url, j.cover_url),
    published_year = coalesce(b.published_year, j.published_year),
    page_count = case when b.page_count is null or (b.page_count < 8 and b.comic_kind is null) then coalesce(j.page_count, b.page_count) else b.page_count end,
    subjects = case when b.subjects = '{}' then j.subjects else b.subjects end,
    publishers = case when b.publishers = '{}' then j.publishers else b.publishers end,
    series_name = coalesce(b.series_name, j.series_name),
    series_slug = case when b.series_name is null then j.series_slug else b.series_slug end,
    series_position = case when b.series_name is null then j.series_position else b.series_position end,
    series_count = case when b.series_name is null then j.series_count else b.series_count end,
    hardcover_series_id = case when b.series_name is null then j.hardcover_series_id else b.hardcover_series_id end,
    gutenberg_id = coalesce(b.gutenberg_id, j.gutenberg_id),
    standard_ebooks_id = coalesce(b.standard_ebooks_id, j.standard_ebooks_id),
    librivox_id = coalesce(b.librivox_id, j.librivox_id),
    apple_books_id = coalesce(b.apple_books_id, j.apple_books_id),
    text_chapters_source = case when 'text' = any (v_chapters) then j.text_chapters_source else b.text_chapters_source end,
    audio_chapters_source = case when 'audio' = any (v_chapters) then j.audio_chapters_source else b.audio_chapters_source end,
    audio_seconds = case when 'audio' = any (v_chapters) then coalesce(j.audio_seconds, b.audio_seconds) else coalesce(b.audio_seconds, j.audio_seconds) end
  where b.id = k.id;

  update app.book_joins set moved = v_moved, chapters_moved = v_chapters where id = v_join;
  perform set_config('app.joining_books', '', true);
  return true;
end;
$$;

/**
 * Take a join back: the rows it moved (and that nobody has moved since) return to their own
 * entry, and the two are kept apart from then on. For maintenance; nothing in the app calls it.
 */
create function app.unjoin_books(p_join uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v app.book_joins;
  k public.books;
  j public.books;
  t record;
begin
  select * into v from app.book_joins where id = p_join and undone_at is null for update;
  if not found then
    return false;
  end if;
  k := jsonb_populate_record(null::public.books, v.kept_before);
  j := jsonb_populate_record(null::public.books, v.joined_before);
  perform set_config('app.joining_books', 'on', true);

  update public.books b set
    isbn13 = case when k.isbn13 is null and b.isbn13 = j.isbn13 then null else b.isbn13 end,
    open_library_id = case when k.open_library_id is null and b.open_library_id = j.open_library_id then null else b.open_library_id end,
    google_books_id = case when k.google_books_id is null and b.google_books_id = j.google_books_id then null else b.google_books_id end,
    goodreads_id = case when k.goodreads_id is null and b.goodreads_id = j.goodreads_id then null else b.goodreads_id end,
    hardcover_id = case when k.hardcover_id is null and b.hardcover_id = j.hardcover_id then null else b.hardcover_id end,
    audible_asin = case when k.audible_asin is null and b.audible_asin = j.audible_asin then null else b.audible_asin end,
    text_chapters_source = case when 'text' = any (v.chapters_moved) then k.text_chapters_source else b.text_chapters_source end,
    audio_chapters_source = case when 'audio' = any (v.chapters_moved) then k.audio_chapters_source else b.audio_chapters_source end
  where b.id = v.kept_id;
  update public.books set
    isbn13 = j.isbn13, open_library_id = j.open_library_id, google_books_id = j.google_books_id,
    goodreads_id = j.goodreads_id, hardcover_id = j.hardcover_id, audible_asin = j.audible_asin,
    series_name = j.series_name, series_slug = j.series_slug, series_position = j.series_position,
    series_count = j.series_count, hardcover_series_id = j.hardcover_series_id,
    merged_into = null
  where id = v.joined_id;

  update public.book_chapters set book_id = v.joined_id where book_id = v.kept_id and kind = any (v.chapters_moved);
  for t in
    select m.key as tab, m.value as rows,
      case m.key when 'book_rounds' then 'winner_book_id' when 'profile_pages' then 'theme_book_id' else 'book_id' end as col,
      case when m.key in ('reading_presence', 'profile_pages', 'top_books') then 'user_id' else 'id' end as pk
    from jsonb_each(v.moved) m
  loop
    execute format(
      'update public.%I set %I = $1 where %I = $2 and %I::text in (select r ->> %L from jsonb_array_elements($3) r)',
      t.tab, t.col, t.col, t.pk, t.pk
    ) using v.joined_id, v.kept_id, t.rows;
  end loop;

  insert into app.books_kept_apart (book_a, book_b)
  values (least(v.kept_id, v.joined_id), greatest(v.kept_id, v.joined_id))
  on conflict do nothing;
  update app.book_joins set undone_at = now() where id = p_join;
  perform set_config('app.joining_books', '', true);
  return true;
end;
$$;

-- ---------------------------------------------------------------------------
-- Finding a book that's already here
-- ---------------------------------------------------------------------------

/**
 * The entry for this title and author, or null when there is none or it isn't certain. Comics
 * stay out: an issue or a graphic novel shares its title with other books, and Metron's ids
 * already keep those to one entry each. p_not is a book it must not be.
 */
create function app.find_book(p_title text, p_subtitle text, p_authors text[], p_pages int, p_not uuid default null)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  c record;
begin
  if cardinality(coalesce(p_authors, '{}')) = 0 then
    return null;
  end if;
  for c in
    select b.id, b.subtitle, b.title, app.compare_books(p_title, p_subtitle, p_authors, p_pages, b.title, b.subtitle, b.authors, b.page_count) as verdict
    from public.books b
    where app.book_main_key(b.title) = app.book_main_key(p_title)
      and b.merged_into is null
      and b.comic_kind is null and b.metron_id is null and b.issue_number is null
      and b.id is distinct from p_not
    order by (select count(*) from public.user_books ub where ub.book_id = b.id) desc, b.created_at, b.id
  loop
    if c.verdict = 'same' then
      return c.id;
    end if;
    if c.verdict = 'maybe' and app.one_subtitle(
      p_title, p_authors,
      (app.book_title_parts(p_title, p_subtitle)).sub, (app.book_title_parts(c.title, c.subtitle)).sub
    ) then
      return c.id;
    end if;
  end loop;
  return null;
end;
$$;

-- Two people adding one book at the same moment take turns, so the second finds the first's.
create function app.adding_book(p_title text)
returns void
language sql
set search_path = ''
as $$
  select pg_advisory_xact_lock(hashtextextended('book:' || coalesce(app.book_main_key(p_title), ''), 0));
$$;

/**
 * Which entry each search result already is: [{"title","subtitle","authors","pages",
 * "open_library_id","isbn13","google_books_id"}, ...] in, (its place in that list, the entry)
 * out. By id, then by title and author, as adding it would: lets search say "In your library"
 * for the edition a reader has under another id. Reads the catalog only.
 */
create function public.match_books(p_books jsonb)
returns table (idx int, book_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select x.idx, x.book_id
  from (
    select (e.ord - 1)::int as idx, coalesce(
      (
        select coalesce(b.merged_into, b.id) from public.books b
        where b.isbn13 = e.b ->> 'isbn13' or b.open_library_id = e.b ->> 'open_library_id' or b.google_books_id = e.b ->> 'google_books_id'
        order by (b.isbn13 = e.b ->> 'isbn13') desc nulls last, b.created_at
        limit 1
      ),
      app.find_book(
        left(e.b ->> 'title', 500), left(e.b ->> 'subtitle', 500),
        array(select left(a, 200) from jsonb_array_elements_text(case when jsonb_typeof(e.b -> 'authors') = 'array' then e.b -> 'authors' else '[]'::jsonb end) a limit 10),
        case when e.b ->> 'pages' ~ '^[0-9]{1,5}$' then (e.b ->> 'pages')::int end
      )) as book_id
    from jsonb_array_elements(case when jsonb_typeof(p_books) = 'array' then p_books else '[]'::jsonb end) with ordinality as e(b, ord)
    where e.ord <= 50 and coalesce(btrim(e.b ->> 'title'), '') <> ''
  ) x
  where x.book_id is not null and auth.uid() is not null;
$$;
revoke all on function public.match_books(jsonb) from public, anon;
grant execute on function public.match_books(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Adding a book
-- ---------------------------------------------------------------------------

create or replace function public.upsert_book(
  p_title text,
  p_authors text[] default '{}',
  p_subtitle text default null,
  p_cover_url text default null,
  p_published_year int default null,
  p_page_count int default null,
  p_isbn13 text default null,
  p_open_library_id text default null,
  p_google_books_id text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_title text := app.tidy_book_title(p_title, p_authors);
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_title is null or char_length(trim(p_title)) = 0 then
    raise exception 'title is required' using errcode = '22023';
  end if;

  perform app.adding_book(v_title);

  select coalesce(merged_into, id) into v_id
  from public.books
  where (p_isbn13 is not null and isbn13 = p_isbn13)
     or (p_open_library_id is not null and open_library_id = p_open_library_id)
     or (p_google_books_id is not null and google_books_id = p_google_books_id)
  order by (isbn13 = p_isbn13) desc nulls last, created_at
  limit 1;

  -- No shared id: another edition, or a file that carries none.
  if v_id is null then
    v_id := app.find_book(v_title, p_subtitle, p_authors, p_page_count);
  end if;

  if v_id is null then
    begin
      insert into public.books (
        title, subtitle, authors, cover_url, published_year, page_count,
        isbn13, open_library_id, google_books_id, created_by
      )
      values (
        v_title, nullif(trim(p_subtitle), ''), coalesce(p_authors, '{}'), p_cover_url, p_published_year,
        p_page_count, p_isbn13, p_open_library_id, p_google_books_id, auth.uid()
      )
      returning id into v_id;
      return v_id;
    exception when unique_violation then
      -- Someone added it a moment ago; use theirs.
      select coalesce(merged_into, id) into v_id
      from public.books
      where (p_isbn13 is not null and isbn13 = p_isbn13)
         or (p_open_library_id is not null and open_library_id = p_open_library_id)
         or (p_google_books_id is not null and google_books_id = p_google_books_id)
      limit 1;
      return v_id;
    end;
  end if;

  -- Fill gaps only; never overwrite what's there. Each identifier is only set when no
  -- other row already claims it.
  begin
  update public.books b
  set subtitle = coalesce(b.subtitle, nullif(trim(p_subtitle), '')),
      cover_url = coalesce(b.cover_url, p_cover_url),
      published_year = coalesce(b.published_year, p_published_year),
      page_count = coalesce(b.page_count, p_page_count),
      isbn13 = coalesce(b.isbn13, case when not exists (select 1 from public.books x where x.isbn13 = p_isbn13) then p_isbn13 end),
      open_library_id = coalesce(b.open_library_id, case when not exists (select 1 from public.books x where x.open_library_id = p_open_library_id) then p_open_library_id end),
      google_books_id = coalesce(b.google_books_id, case when not exists (select 1 from public.books x where x.google_books_id = p_google_books_id) then p_google_books_id end)
  where b.id = v_id;
  exception when unique_violation then
    null; -- lost a race to fill an identifier; the book itself is fine
  end;
  return v_id;
end;
$$;

create or replace function public.import_book(p_import uuid, p_row jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_import public.imports;
  v_title text := left(trim(p_row ->> 'title'), 500);
  v_authors text[];
  v_isbn text := case when p_row ->> 'isbn13' ~ '^[0-9]{13}$' then p_row ->> 'isbn13' end;
  v_goodreads text := case when p_row ->> 'goodreads_id' ~ '^[0-9]{1,15}$' then p_row ->> 'goodreads_id' end;
  v_hardcover text := case when p_row ->> 'hardcover_id' ~ '^[0-9]{1,12}$' then p_row ->> 'hardcover_id' end;
  v_asin text := case when p_row ->> 'audible_asin' ~ '^[0-9A-Z]{10}$' then p_row ->> 'audible_asin' end;
  v_audio_seconds int;
  v_progress numeric;
  v_ol text := case when p_row ->> 'open_library_id' ~ '^OL[0-9]{1,12}[MW]$' then p_row ->> 'open_library_id' end;
  v_google text := case when p_row ->> 'google_books_id' ~ '^[A-Za-z0-9_-]{1,40}$' then p_row ->> 'google_books_id' end;
  v_cover text := case when p_row ->> 'cover_url' ~ '^https://' then left(p_row ->> 'cover_url', 1000) end;
  v_pages int;
  v_year int;
  v_series text := left(nullif(trim(p_row ->> 'series_name'), ''), 300);
  v_series_pos numeric;
  v_status public.shelf_status;
  v_rating smallint;
  v_started date;
  v_finished date;
  v_read_count smallint;
  v_format public.reading_format;
  v_moods text[];
  v_pace public.book_pace;
  v_total_pages int;
  v_review text := left(nullif(trim(p_row ->> 'review'), ''), 5000);
  v_spoilers boolean := coalesce((p_row ->> 'review_has_spoilers')::boolean, false);
  v_check boolean := coalesce((p_row ->> 'needs_check')::boolean, false);
  v_original jsonb := case when jsonb_typeof(p_row -> 'original') = 'object' then p_row -> 'original' end;
  v_external text := left(nullif(trim(p_row ->> 'external_id'), ''), 100);
  v_book uuid;
  v_entry uuid;
  v_existing public.user_books;
  v_result text;
  v_shelf text;
  v_collection uuid;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select * into v_import from public.imports where id = p_import and user_id = auth.uid();
  if not found or v_import.undone_at is not null then
    raise exception 'not your import' using errcode = '42501';
  end if;
  if v_title is null or v_title = '' then
    raise exception 'title is required' using errcode = '22023';
  end if;

  -- Loose values become null rather than failing the whole row.
  begin v_status := (p_row ->> 'status')::public.shelf_status; exception when others then v_status := null; end;
  if v_status is null then
    raise exception 'status is required' using errcode = '22023';
  end if;
  begin v_format := (p_row ->> 'format')::public.reading_format; exception when others then v_format := null; end;
  begin v_pages := (p_row ->> 'page_count')::int; exception when others then v_pages := null; end;
  begin v_year := (p_row ->> 'published_year')::int; exception when others then v_year := null; end;
  begin v_series_pos := (p_row ->> 'series_position')::numeric; exception when others then v_series_pos := null; end;
  begin v_rating := (p_row ->> 'rating')::smallint; exception when others then v_rating := null; end;
  begin v_started := (p_row ->> 'started_on')::date; exception when others then v_started := null; end;
  begin v_finished := (p_row ->> 'finished_on')::date; exception when others then v_finished := null; end;
  begin v_read_count := (p_row ->> 'read_count')::smallint; exception when others then v_read_count := null; end;
  begin v_total_pages := (p_row ->> 'total_pages')::int; exception when others then v_total_pages := null; end;
  begin v_pace := (p_row ->> 'pace')::public.book_pace; exception when others then v_pace := null; end;
  begin v_audio_seconds := (p_row ->> 'audio_seconds')::int; exception when others then v_audio_seconds := null; end;
  begin v_progress := round((p_row ->> 'progress_percent')::numeric, 2); exception when others then v_progress := null; end;

  if v_pages is not null and v_pages not between 1 and 50000 then v_pages := null; end if;
  if v_total_pages is not null and v_total_pages not between 1 and 50000 then v_total_pages := null; end if;
  if v_year is not null and v_year not between 1 and 3000 then v_year := null; end if;
  if v_series_pos is not null and v_series_pos not between 0 and 9999 then v_series_pos := null; end if;
  if v_rating is not null and v_rating not between 1 and 10 then v_rating := null; end if;
  if v_read_count is not null and v_read_count not between 0 and 1000 then v_read_count := null; end if;
  if v_finished > current_date + 1 then v_finished := null; end if;
  if v_started > current_date + 1 then v_started := null; end if;
  if v_status <> 'finished' then v_finished := null; end if;
  if v_started is not null and v_finished is not null and v_started > v_finished then v_started := null; end if;
  if v_review is null then v_spoilers := false; end if;
  if v_audio_seconds is not null and v_audio_seconds not between 1 and 999999 then v_audio_seconds := null; end if;
  if v_progress is not null and (v_progress not between 0 and 100 or v_status <> 'reading') then v_progress := null; end if;

  select coalesce(array_agg(left(trim(a), 200)) filter (where trim(a) <> ''), '{}')
  into v_authors
  from (select jsonb_array_elements_text(case when jsonb_typeof(p_row -> 'authors') = 'array' then p_row -> 'authors' else '[]'::jsonb end) as a limit 10) x;

  -- Moods in Book Worms' own words only, five at most (the column's rule).
  select coalesce(array_agg(m), '{}')
  into v_moods
  from (
    select distinct lower(trim(x)) as m
    from jsonb_array_elements_text(case when jsonb_typeof(p_row -> 'moods') = 'array' then p_row -> 'moods' else '[]'::jsonb end) x
    where lower(trim(x)) = any (array[
      'adventurous', 'challenging', 'dark', 'emotional', 'funny', 'hopeful', 'informative',
      'inspiring', 'lighthearted', 'mysterious', 'reflective', 'relaxing', 'sad', 'tense'
    ])
    order by 1
    limit 5
  ) picked;

  -- The book: by Goodreads, Hardcover or Audible id, ISBN, Open Library work, Google volume; then by
  -- title and author, which is how an export's own edition meets the one already here; else a new one.
  perform app.adding_book(v_title);
  select coalesce(merged_into, id) into v_book
  from public.books
  where (v_goodreads is not null and goodreads_id = v_goodreads)
     or (v_hardcover is not null and hardcover_id = v_hardcover)
     or (v_asin is not null and audible_asin = v_asin)
     or (v_isbn is not null and isbn13 = v_isbn)
     or (v_ol is not null and open_library_id = v_ol)
     or (v_google is not null and google_books_id = v_google)
  order by (goodreads_id = v_goodreads) desc nulls last, (hardcover_id = v_hardcover) desc nulls last, (audible_asin = v_asin) desc nulls last, (isbn13 = v_isbn) desc nulls last, created_at
  limit 1;

  if v_book is null then
    v_book := app.find_book(v_title, null, v_authors, v_pages);
  end if;

  if v_book is null then
    begin
      insert into public.books (title, authors, cover_url, page_count, isbn13, published_year, goodreads_id, hardcover_id, audible_asin, audio_seconds, open_library_id, google_books_id, series_name, series_position, created_by)
      values (v_title, v_authors, v_cover, v_pages, v_isbn, v_year, v_goodreads, v_hardcover, v_asin, v_audio_seconds, v_ol, v_google, v_series, v_series_pos, auth.uid())
      returning id into v_book;
    exception when unique_violation then
      select coalesce(merged_into, id) into v_book from public.books
      where (v_goodreads is not null and goodreads_id = v_goodreads)
         or (v_hardcover is not null and hardcover_id = v_hardcover)
         or (v_asin is not null and audible_asin = v_asin)
         or (v_isbn is not null and isbn13 = v_isbn)
         or (v_ol is not null and open_library_id = v_ol)
         or (v_google is not null and google_books_id = v_google)
      limit 1;
    end;
  end if;

  -- Fill gaps only. Identifiers only when no other row claims them.
  begin
    update public.books b
    set cover_url = coalesce(b.cover_url, v_cover),
        page_count = coalesce(b.page_count, v_pages),
        published_year = coalesce(b.published_year, v_year),
        authors = case when b.authors = '{}' then v_authors else b.authors end,
        series_name = coalesce(b.series_name, v_series),
        series_position = case when b.series_name is null then coalesce(b.series_position, v_series_pos) else b.series_position end,
        goodreads_id = coalesce(b.goodreads_id, case when not exists (select 1 from public.books x where x.goodreads_id = v_goodreads) then v_goodreads end),
        hardcover_id = coalesce(b.hardcover_id, case when not exists (select 1 from public.books x where x.hardcover_id = v_hardcover) then v_hardcover end),
        audible_asin = coalesce(b.audible_asin, case when not exists (select 1 from public.books x where x.audible_asin = v_asin) then v_asin end),
        audio_seconds = coalesce(b.audio_seconds, v_audio_seconds),
        isbn13 = coalesce(b.isbn13, case when not exists (select 1 from public.books x where x.isbn13 = v_isbn) then v_isbn end),
        open_library_id = coalesce(b.open_library_id, case when not exists (select 1 from public.books x where x.open_library_id = v_ol) then v_ol end),
        google_books_id = coalesce(b.google_books_id, case when not exists (select 1 from public.books x where x.google_books_id = v_google) then v_google end)
    where b.id = v_book;
  exception when unique_violation then
    null;
  end;

  select * into v_existing from public.user_books where user_id = auth.uid() and book_id = v_book;

  if found then
    -- Already on the shelf: the reader's own status and progress win; fill blanks only.
    v_entry := v_existing.id;
    update public.user_books ub
    set rating = coalesce(ub.rating, v_rating),
        started_on = case when ub.started_on is null and (ub.finished_on is null or v_started <= ub.finished_on) then v_started else ub.started_on end,
        finished_on = case
          when ub.status = 'finished' and ub.finished_on is null and (ub.started_on is null or v_finished >= ub.started_on) then v_finished
          else ub.finished_on
        end,
        read_count = coalesce(ub.read_count, v_read_count),
        total_pages = coalesce(ub.total_pages, v_total_pages),
        review = coalesce(ub.review, v_review),
        review_has_spoilers = case when ub.review is null and v_review is not null then v_spoilers else ub.review_has_spoilers end,
        moods = case when ub.moods = '{}' then v_moods else ub.moods end,
        pace = coalesce(ub.pace, v_pace),
        external_id = coalesce(ub.external_id, v_external)
    where ub.id = v_entry;
    v_result := 'merged';
    update public.imports set merged = merged + 1 where id = p_import;
  else
    insert into public.user_books (
      book_id, status, format, total_pages, rating, review, review_has_spoilers, moods, pace, reviewed_at,
      started_on, finished_on, read_count, source, external_id, import_id, needs_check, import_original,
      progress_percent
    )
    values (
      v_book, v_status, v_format, v_total_pages, v_rating, v_review, v_spoilers, v_moods, v_pace,
      case when v_rating is not null or v_review is not null or v_moods <> '{}' or v_pace is not null then coalesce(v_finished::timestamptz, now()) end,
      v_started, v_finished, v_read_count, v_import.source, v_external, p_import, v_check,
      case when v_check then v_original end,
      case when v_status = 'finished' then 100 else coalesce(v_progress, 0) end
    )
    returning id into v_entry;
    -- Inserting as finished fires user_books_finished, which stamps today. Put back the
    -- real date, or none: a past read with no date counts as read but toward no year.
    if v_status = 'finished' then
      update public.user_books set finished_on = v_finished where id = v_entry;
    end if;
    v_result := 'added';
    update public.imports set added = added + 1 where id = p_import;
  end if;

  -- Custom shelves, merged by name with the reader's own. Past the shelf limit they're skipped.
  if jsonb_typeof(p_row -> 'shelves') = 'array' then
    for v_shelf in
      select distinct left(btrim(s), 60) from jsonb_array_elements_text(p_row -> 'shelves') s
      where char_length(btrim(s)) between 1 and 60
      limit 20
    loop
      select id into v_collection from public.collections
      where user_id = auth.uid() and lower(btrim(name)) = lower(v_shelf);
      if v_collection is null then
        begin
          insert into public.collections (user_id, name, import_id) values (auth.uid(), v_shelf, p_import)
          returning id into v_collection;
        exception when others then
          v_collection := null;
        end;
      end if;
      if v_collection is not null then
        insert into public.collection_books (collection_id, user_book_id) values (v_collection, v_entry)
        on conflict do nothing;
      end if;
    end loop;
  end if;

  return jsonb_build_object('book_id', v_book, 'user_book_id', v_entry, 'result', v_result);
end;
$$;

create or replace function public.upsert_comic(
  p_title text,
  p_kind public.comic_kind,
  p_metron_id text default null,
  p_metron_series_id text default null,
  p_series_name text default null,
  p_issue_number text default null,
  p_series_position numeric default null,
  p_series_count int default null,
  p_authors text[] default '{}',
  p_cover_url text default null,
  p_published_year int default null,
  p_page_count int default null,
  p_isbn13 text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_comic boolean;
  v_number text := nullif(trim(p_issue_number), '');
  v_series text := nullif(trim(p_series_name), '');
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_title is null or char_length(trim(p_title)) = 0 then
    raise exception 'title is required' using errcode = '22023';
  end if;

  select coalesce(merged_into, id), (comic_kind is not null or (p_metron_id is not null and metron_id = p_metron_id))
  into v_id, v_comic
  from public.books
  where (p_metron_id is not null and metron_id = p_metron_id)
     or (p_isbn13 is not null and isbn13 = p_isbn13)
  order by (metron_id = p_metron_id) desc nulls last, created_at
  limit 1;

  if v_id is null then
    begin
      insert into public.books (
        title, authors, cover_url, published_year, page_count, isbn13, comic_kind, issue_number,
        metron_id, metron_series_id, series_name, series_position, series_count, created_by
      )
      values (
        trim(p_title), coalesce(p_authors, '{}'), p_cover_url, p_published_year, p_page_count, p_isbn13, p_kind,
        v_number, p_metron_id, p_metron_series_id, v_series, p_series_position, p_series_count, auth.uid()
      )
      returning id into v_id;
      return v_id;
    exception when unique_violation then
      select coalesce(merged_into, id) into v_id
      from public.books
      where (p_metron_id is not null and metron_id = p_metron_id)
         or (p_isbn13 is not null and isbn13 = p_isbn13)
      limit 1;
      return v_id;
    end;
  end if;

  -- Found only by ISBN and not a comic: it's someone's ordinary book. Hand it back as it is.
  if not v_comic then
    return v_id;
  end if;

  begin
    update public.books b
    set cover_url = coalesce(b.cover_url, p_cover_url),
        published_year = coalesce(b.published_year, p_published_year),
        page_count = coalesce(b.page_count, p_page_count),
        comic_kind = coalesce(b.comic_kind, p_kind),
        issue_number = coalesce(b.issue_number, v_number),
        series_name = coalesce(b.series_name, v_series),
        series_position = coalesce(b.series_position, p_series_position),
        series_count = coalesce(b.series_count, p_series_count),
        metron_series_id = coalesce(b.metron_series_id, p_metron_series_id),
        metron_id = coalesce(b.metron_id, case when not exists (select 1 from public.books x where x.metron_id = p_metron_id) then p_metron_id end),
        isbn13 = coalesce(b.isbn13, case when not exists (select 1 from public.books x where x.isbn13 = p_isbn13) then p_isbn13 end)
    where b.id = v_id;
  exception when unique_violation then
    null;
  end;
  return v_id;
end;
$$;

/**
 * "Wrong book" on an import: move the entry to the book the export named, which is any entry
 * but the wrong one. False when the reader already has that book.
 */
create function public.use_import_original(p_entry uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_entry public.user_books;
  v_title text;
  v_authors text[];
  v_pages int;
  v_book uuid;
begin
  select * into v_entry from public.user_books
  where id = p_entry and user_id = auth.uid() and import_original is not null
  for update;
  if not found then
    raise exception 'not your book' using errcode = '42501';
  end if;
  v_title := left(btrim(v_entry.import_original ->> 'title'), 500);
  if coalesce(v_title, '') = '' then
    return false;
  end if;
  v_authors := array(
    select left(btrim(a), 200)
    from jsonb_array_elements_text(case when jsonb_typeof(v_entry.import_original -> 'authors') = 'array' then v_entry.import_original -> 'authors' else '[]'::jsonb end) a
    where btrim(a) <> '' limit 10);
  if v_entry.import_original ->> 'pages' ~ '^[1-9][0-9]{0,4}$' and (v_entry.import_original ->> 'pages')::int <= 50000 then
    v_pages := (v_entry.import_original ->> 'pages')::int;
  end if;

  perform app.adding_book(v_title);
  v_book := app.find_book(v_title, null, v_authors, v_pages, v_entry.book_id);
  if v_book is null then
    -- No catalog ids, so it can't latch onto the wrong match again.
    insert into public.books (title, authors, page_count, created_by)
    values (v_title, v_authors, v_pages, auth.uid())
    returning id into v_book;
    insert into app.books_kept_apart (book_a, book_b)
    values (least(v_book, v_entry.book_id), greatest(v_book, v_entry.book_id))
    on conflict do nothing;
  end if;
  if exists (select 1 from public.user_books where user_id = auth.uid() and book_id = v_book) then
    return false;
  end if;
  update public.user_books
  set book_id = v_book, needs_check = false, import_original = null, cover_url = null
  where id = p_entry;
  return true;
end;
$$;
revoke all on function public.use_import_original(uuid) from public, anon;
grant execute on function public.use_import_original(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- The nightly pass, and today's joins
-- ---------------------------------------------------------------------------

/**
 * Joins the entries that have become recognizable as one book since they were added. The one
 * with the most readers is kept; comics, pairs kept apart and pairs somebody has both of are
 * left alone. Returns how many it joined.
 */
create function app.join_split_books(p_limit int default 50)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_joined int := 0;
  p record;
begin
  for p in
    select a.id as a_id, b.id as b_id, a.title
    from public.books a
    join public.books b on app.book_main_key(b.title) = app.book_main_key(a.title) and b.id > a.id
    where a.merged_into is null and b.merged_into is null
      and a.comic_kind is null and a.metron_id is null and a.issue_number is null
      and b.comic_kind is null and b.metron_id is null and b.issue_number is null
      and cardinality(a.authors) > 0 and cardinality(b.authors) > 0
      and not exists (select 1 from app.books_kept_apart x where x.book_a = a.id and x.book_b = b.id)
      and app.compare_books(a.title, a.subtitle, a.authors, a.page_count, b.title, b.subtitle, b.authors, b.page_count) = 'same'
    order by a.created_at, b.created_at
  loop
    exit when v_joined >= p_limit;
    if app.join_books(app.better_entry(p.a_id, p.b_id), case when app.better_entry(p.a_id, p.b_id) = p.a_id then p.b_id else p.a_id end, 'nightly') then
      v_joined := v_joined + 1;
    end if;
  end loop;
  return v_joined;
end;
$$;

-- The entry to keep: most readers, then one that has an Open Library record, then the older.
create function app.better_entry(p_a uuid, p_b uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select b.id from public.books b
  where b.id in (p_a, p_b)
  order by
    (select count(*) from public.user_books ub where ub.book_id = b.id) + (select count(*) from public.club_books cb where cb.book_id = b.id) desc,
    (b.open_library_id is not null) desc, b.created_at, b.id
  limit 1;
$$;

revoke all on function app.join_books(uuid, uuid, text), app.unjoin_books(uuid), app.join_split_books(int),
  app.find_book(text, text, text[], int, uuid), app.adding_book(text) from public;

do $$
begin
  -- Only where pg_cron runs (Supabase), as with the other jobs.
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('aurora-join-split-books', '23 9 * * *', 'select app.join_split_books()');
  end if;
end;
$$;

-- Every split pair in the library on 2026-12-23, checked by hand: (keep, join).
select app.join_books(kept::uuid, joined::uuid, 'audit 2026-12-23')
from (values
  -- The 7½ Deaths of Evelyn Hardcastle, 11/22/63, Dark Matter, Piranesi: readers on both.
  ('28369436-3b8b-43fc-84df-8ffb0280ff21', '7700d141-ec14-4d1e-ab54-dd318eab260b'),
  ('520ea177-d27c-43d9-978f-d385ce6f2873', '17a714c6-d73d-4b28-8331-4006a02b5217'),
  ('bdcd59cf-e08f-40a6-992b-942168e1b49d', '932bc311-c50e-45eb-99eb-9ec91d56f490'),
  ('443caf45-cc33-4469-bcb7-4571a81d3e61', '8033ceb7-c77c-4e32-a335-b4e5a3724cc8'),
  -- Left over with no readers: Catching Fire, five Harry Potters and so on.
  ('ecb59b54-50bf-48b1-b29f-013afc1d6d79', 'f06fba12-1106-4382-83d4-478d2bf056ad'),
  ('84fc5cdc-e937-4d39-af69-88f22a006339', '46d470a0-34cd-4d21-92db-77de17bda592'),
  ('209ce2b0-9ec7-4a9c-87c5-333cdaee208f', '2d65ba45-ea2f-4627-b872-e808411b1e9b'),
  ('fa72d169-9a4e-46bf-ab6b-2be3aa180769', '6d7a923e-1621-4732-91b0-5ea349bc5208'),
  ('41aa45b4-a1c6-4035-92ab-e378583b9f4f', 'b4e5e803-dcba-40f0-9f66-3b5c5f844f5e'),
  ('062db13c-fdc2-46b9-916a-6e17dbd9a2a1', '5ec93172-6bca-427d-a03e-0ff0fbed3451'),
  ('7a719ba3-fa04-412b-add9-1c7a1bc93c96', '5eb8d2a2-6ed6-4493-bedb-b5a452d1ca8a'),
  ('0c7354b2-e434-4c3e-94e5-6874be4fd0a3', '83dfd3ed-2724-4cc5-81a4-6a6b6e118024')
) as pairs(kept, joined);

update public.books set title = 'The 7 ½ Deaths of Evelyn Hardcastle'
where id = '28369436-3b8b-43fc-84df-8ffb0280ff21' and title = 'The 7 1/2 deaths of Evelyn Hardcastle';
