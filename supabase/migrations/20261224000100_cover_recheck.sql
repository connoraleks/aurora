-- Cover picking now uses every cover Open Library's librarians set for a work and prefers
-- the publisher that keeps reprinting a book over a one-off edition (The Martian had come
-- out as a Polish edition). Re-check every automatic Open Library cover once. Covers a
-- reader or club chose live on user_books / club_books and are untouched; Hardcover covers
-- are kept by the checker.
update public.books
set cover_checked_at = null
where cover_url like 'https://covers.openlibrary.org/%';
