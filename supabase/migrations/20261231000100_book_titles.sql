-- Our own index of book titles, so search can suggest books within a fraction of a second
-- instead of waiting on the outside catalogs (a second or more per search).
--
-- Filled by the server: the well-known books from every search answer, and the most-read
-- books of the catalog. Seeded here with the books people have already shelved.
-- Holds only public catalog facts (title, authors, cover, ISBN, how widely read). Nothing
-- about who searched or who has a book. Server only (service role): no policies.
create table public.book_titles (
  key text primary key check (char_length(key) <= 80),
  lang text not null default 'eng',
  title text not null check (char_length(title) between 1 and 500),
  subtitle text,
  authors text[] not null default '{}',
  cover_url text check (cover_url is null or cover_url ~ '^https://'),
  published_year int,
  page_count int,
  isbn13 text,
  open_library_id text,
  google_books_id text,
  -- How widely read (catalog reading logs plus Hardcover shelves): orders the suggestions.
  readers int not null default 0,
  -- Title and authors in lower case, letters and digits only, single spaces.
  search_key text not null check (char_length(search_key) <= 1200),
  updated_at timestamptz not null default now()
);

alter table public.book_titles enable row level security;
revoke all on table public.book_titles from anon, authenticated;
grant all on table public.book_titles to service_role;

create index book_titles_lang_readers_idx on public.book_titles (lang, readers desc);

-- Books whose title or author has a word starting with every word typed, best known first.
-- p_key is what was typed, already reduced to lower-case letters, digits and single spaces.
create function public.suggest_books(p_key text, p_lang text, p_limit int default 8)
returns setof public.book_titles
language sql
stable
set search_path = ''
as $$
  with words as (
    select array_agg('\m' || regexp_replace(word, '([^[:alnum:]])', '\\\1', 'g')) as starts
    from regexp_split_to_table(btrim(p_key), ' +') as word
    where word <> ''
  )
  select t.*
  from public.book_titles t, words w
  where t.lang = p_lang
    and w.starts is not null
    and t.search_key ~ all (w.starts)
  order by (t.search_key like btrim(p_key) || '%') desc, t.readers desc, t.title
  limit least(greatest(p_limit, 1), 20);
$$;

revoke execute on function public.suggest_books(text, text, int) from public, anon, authenticated;
grant execute on function public.suggest_books(text, text, int) to service_role;

-- Start with the books already on people's shelves (catalog books only), most-shelved first.
insert into public.book_titles (key, lang, title, subtitle, authors, cover_url, published_year, page_count, isbn13, open_library_id, google_books_id, readers, search_key)
select
  'eng|ol:' || b.open_library_id,
  'eng',
  b.title,
  b.subtitle,
  b.authors,
  b.cover_url,
  b.published_year,
  b.page_count,
  b.isbn13,
  b.open_library_id,
  null,
  25 + (select count(*) from public.user_books ub where ub.book_id = b.id)::int,
  left(btrim(regexp_replace(lower(b.title || ' ' || array_to_string(b.authors, ' ')), '[^[:alnum:]]+', ' ', 'g')), 1200)
from public.books b
where b.open_library_id ~ '^OL[0-9]+W$'
  and cardinality(b.authors) > 0
on conflict (key) do nothing;
