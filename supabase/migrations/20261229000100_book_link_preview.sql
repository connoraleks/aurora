-- Link previews for shared book pages (bookworms.live/books/<id>).
--
-- Book pages need a sign-in, so a chat app fetching a shared link lands on /sign-in?next=/books/<id>.
-- The sign-in page calls this to name the book in the preview. It returns only public catalog
-- facts (title, authors, cover) for one book, and only to someone who already has its id.
-- Nothing about who reads it, shelves, progress or reviews.
create function public.book_link_preview(p_book_id uuid)
returns table (title text, authors text[], cover_url text)
language sql
stable
security definer
set search_path = ''
as $$
  select b.title, b.authors, b.cover_url
  from public.books b
  where b.id = p_book_id;
$$;

revoke execute on function public.book_link_preview(uuid) from public;
grant execute on function public.book_link_preview(uuid) to anon, authenticated;
