-- 20270412000200 gave Dune today's cover in the catalog. Search keeps two copies of its own: the
-- saved answer to "dune" (shown for up to 30 days) and the title index behind suggestions as you
-- type. Both still had the 1990 one. Same swap, same one picture, so no other book changes.
update public.book_search_cache
set results = replace(results::text, '/b/id/284504-', '/b/id/15110282-')::jsonb
where results::text like '%/b/id/284504-%';

update public.book_titles
set cover_url = 'https://covers.openlibrary.org/b/id/15110282-L.jpg'
where open_library_id = 'OL893414W' and cover_url = 'https://covers.openlibrary.org/b/id/284504-L.jpg';
