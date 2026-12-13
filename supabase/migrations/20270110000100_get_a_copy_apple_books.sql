-- "Get a copy": a link to the book on Apple Books, beside Kindle and Audible. Apple Books has
-- no search page to link to, so the link needs the book's id there. The first reader to open
-- a book's page has the website ask Apple's search for it, and the answer is saved here.

alter table public.books
  add column apple_books_id text,
  add column apple_books_checked_at timestamptz,
  add constraint books_apple_books_id check (apple_books_id is null or apple_books_id ~ '^[1-9][0-9]{0,14}$');

-- Any signed-in reader's visit can fill this in, once. Anything that isn't a store id is
-- dropped, so the worst a caller can do is point a book at the wrong page on Apple Books.
create function public.set_book_apple_books(p_book uuid, p_apple_books text)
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
    and auth.uid() is not null
    and apple_books_checked_at is null;
$$;

revoke execute on function public.set_book_apple_books(uuid, text) from public, anon;
grant execute on function public.set_book_apple_books(uuid, text) to authenticated;
