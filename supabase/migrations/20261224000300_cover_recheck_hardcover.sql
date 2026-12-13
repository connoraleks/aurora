-- HARDCOVER_API_TOKEN is now set in production, so automatic covers can follow the edition
-- most readers shelved on Hardcover. Most books were re-checked before the key was there:
-- re-check every automatic Open Library cover once more. Covers a reader or club chose
-- (user_books / club_books) and Hardcover covers are untouched.
update public.books
set cover_checked_at = null
where cover_url like 'https://covers.openlibrary.org/%';
