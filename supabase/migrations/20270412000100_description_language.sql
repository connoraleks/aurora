-- A book's description can be in a language the app isn't in: Open Library keeps one text for
-- all of a book's editions, and Katabasis had a French one. The website now takes English text
-- only, and when it opens a book saved with another language it looks again and replaces it.
--
-- set_book_details fills a description in once and never changes it, so replacing one is its
-- own function: for the server only, and only while the text is still the one it looked at.
-- With no English text anywhere, the description goes (p_description null). A description
-- without a source isn't from a catalog and is left alone.

create function public.replace_book_description(p_book uuid, p_was text, p_description text, p_source text)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.books
  set description = nullif(left(trim(p_description), 6000), ''),
      description_source = case when nullif(trim(p_description), '') is null then null else p_source end,
      details_checked_at = now()
  where id = p_book
    and description = p_was
    and description_source is not null
    and (nullif(trim(p_description), '') is null or p_source in ('open_library', 'google_books'));
$$;

revoke execute on function public.replace_book_description(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.replace_book_description(uuid, text, text, text) to service_role;
