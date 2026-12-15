-- Catalog facts the website looks up (a book's description, genres, free editions,
-- publishers and Apple Books page) were saved through functions any signed-in reader could
-- call directly, with their own text, and the first write won. A reader could give any book
-- that nobody had opened yet a description of their choosing, for everyone.
--
-- The website now saves them with the server's key after doing the lookup itself, so these
-- four are for the service role only. They still fill each answer in once.

create or replace function public.set_book_details(p_book uuid, p_description text, p_source text)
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
    and details_checked_at is null;
$$;

create or replace function public.set_book_subjects(p_book uuid, p_subjects text[])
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
    and subjects_checked_at is null;
$$;

create or replace function public.set_book_sources(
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
    and sources_checked_at is null;
$$;

create or replace function public.set_book_apple_books(p_book uuid, p_apple_books text)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.books
  set apple_books_id = case when p_apple_books ~ '^[1-9][0-9]{0,14}$' then p_apple_books end,
      apple_books_checked_at = now()
  where id = p_book
    and apple_books_checked_at is null;
$$;

revoke execute on function public.set_book_details(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.set_book_subjects(uuid, text[]) from public, anon, authenticated;
revoke execute on function public.set_book_sources(uuid, text[], text, text, text) from public, anon, authenticated;
revoke execute on function public.set_book_apple_books(uuid, text) from public, anon, authenticated;

grant execute on function public.set_book_details(uuid, text, text) to service_role;
grant execute on function public.set_book_subjects(uuid, text[]) to service_role;
grant execute on function public.set_book_sources(uuid, text[], text, text, text) to service_role;
grant execute on function public.set_book_apple_books(uuid, text) to service_role;
