-- "Get a copy" on the book page: where a book can be had as a file the reader owns.
-- Free public-domain editions (Standard Ebooks, Project Gutenberg, LibriVox) and who
-- publishes the book, which says whether its ebooks are sold without DRM. The first reader
-- to open a book's page looks these up on Open Library and saves them on the catalog row.
-- Only ids and names are stored, never book files.

alter table public.books
  add column publishers text[] not null default '{}',
  add column gutenberg_id text,
  add column standard_ebooks_id text,
  add column librivox_id text,
  add column sources_checked_at timestamptz,
  add constraint books_publishers check (cardinality(publishers) <= 40),
  add constraint books_gutenberg_id check (gutenberg_id is null or gutenberg_id ~ '^[1-9][0-9]{0,8}$'),
  add constraint books_librivox_id check (librivox_id is null or librivox_id ~ '^[1-9][0-9]{0,8}$'),
  -- A path under standardebooks.org/ebooks/: author/title, sometimes /translator/illustrator.
  add constraint books_standard_ebooks_id check (
    standard_ebooks_id is null
    or (char_length(standard_ebooks_id) <= 200 and standard_ebooks_id ~ '^[a-z0-9_-]+(/[a-z0-9_-]+){1,3}$')
  );

-- Any signed-in reader's visit can fill these in, once. Anything that isn't shaped like a
-- real id is dropped, so the worst a caller can do is point a book at the wrong free edition
-- on those three sites or name the wrong publisher.
create function public.set_book_sources(
  p_book uuid,
  p_publishers text[],
  p_gutenberg text,
  p_standard_ebooks text,
  p_librivox text
)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.books
  set publishers = coalesce((
        select array_agg(name order by ord)
        from (
          select left(trim(p), 120) as name, min(ord) as ord
          from unnest(p_publishers) with ordinality as t (p, ord)
          where nullif(trim(p), '') is not null
          group by 1
          order by 2
          limit 40
        ) names
      ), '{}'),
      gutenberg_id = case when p_gutenberg ~ '^[1-9][0-9]{0,8}$' then p_gutenberg end,
      librivox_id = case when p_librivox ~ '^[1-9][0-9]{0,8}$' then p_librivox end,
      standard_ebooks_id = case
        when char_length(p_standard_ebooks) <= 200 and p_standard_ebooks ~ '^[a-z0-9_-]+(/[a-z0-9_-]+){1,3}$' then p_standard_ebooks
      end,
      sources_checked_at = now()
  where id = p_book
    and auth.uid() is not null
    and sources_checked_at is null;
$$;

revoke execute on function public.set_book_sources(uuid, text[], text, text, text) from public, anon;
grant execute on function public.set_book_sources(uuid, text[], text, text, text) to authenticated;
