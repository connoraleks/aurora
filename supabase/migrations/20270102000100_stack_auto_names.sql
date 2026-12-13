-- Stacks keep an automatic name (the series their books share, else the author, else
-- "Stack") until the reader renames them; then their own name sticks. The app works the
-- name out from the books and saves it here, so older app versions show it too.
-- books.series_checked_at: when the app last asked Hardcover for a book's series, so a book
-- with none isn't looked up again on every visit.

alter table public.book_stacks add column auto_name boolean not null default true;

-- Existing stacks: a name other than "Stack" or one of its books' first author was typed in.
update public.book_stacks s
set auto_name = false
where s.name <> 'Stack'
  and not exists (
    select 1
    from public.user_books ub
    join public.books b on b.id = ub.book_id
    where ub.stack_id = s.id and btrim(b.authors[1]) = s.name
  );

alter table public.books add column series_checked_at timestamptz;
