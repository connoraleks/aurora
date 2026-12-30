-- Dune showed Ace's 1990 cover beside today's covers of the other five books. Its paperback
-- has kept one ISBN since 1990, and the cover check took the oldest of that ISBN's records;
-- rankEditions (src/domain/covers.ts) now takes the newest when an ISBN was reprinted for
-- years. This puts Dune's current cover on what was already picked, by name, so no other book
-- changes. Covers a reader or club chose live on user_books / club_books and are untouched.
update public.work_covers
set cover_url = 'https://covers.openlibrary.org/b/id/15110282-L.jpg'
where open_library_id = 'OL893414W' and cover_url = 'https://covers.openlibrary.org/b/id/284504-L.jpg';

update public.books
set cover_url = 'https://covers.openlibrary.org/b/id/15110282-L.jpg'
where open_library_id = 'OL893414W' and cover_url = 'https://covers.openlibrary.org/b/id/284504-L.jpg';
