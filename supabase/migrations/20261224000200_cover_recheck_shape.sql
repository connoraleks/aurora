-- Automatic covers now skip images that aren't book-shaped (The Maze Runner had a wide
-- wraparound scan). Re-check every automatic Open Library cover once more. Covers a reader
-- or club chose (user_books / club_books) and Hardcover covers are untouched.
update public.books
set cover_checked_at = null
where cover_url like 'https://covers.openlibrary.org/%';
