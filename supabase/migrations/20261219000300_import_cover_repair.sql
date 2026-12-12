-- First real Goodreads import (2026-12-12): most books came in without covers, because the
-- cover check ran on many books at once, Open Library throttled it, and failures were left
-- for a later check that the app runs only every half hour. The check now goes one book at a
-- time. Re-check every book still without a cover so the next pass fills them in.
update public.books set cover_checked_at = null
where cover_url is null and cover_checked_at is not null;

-- Sample editions saved under their label ("SAMPLER ONLY: Catching Fire"): use the real
-- title, and drop the sample's ISBN so the cover check finds the real book.
update public.user_books ub set total_pages = null
from public.books b
where b.id = ub.book_id and ub.total_pages = b.page_count
  and b.title ~* '^(sampler only|sampler|free sampler|free preview|preview|excerpt|sneak peek)\s*[:\-–—]\s*\S';

update public.books
set title = btrim(regexp_replace(title, '^(sampler only|sampler|free sampler|free preview|preview|excerpt|sneak peek)\s*[:\-–—]\s*', '', 'i')),
    isbn13 = null,
    page_count = null,
    cover_checked_at = null
where title ~* '^(sampler only|sampler|free sampler|free preview|preview|excerpt|sneak peek)\s*[:\-–—]\s*\S';
