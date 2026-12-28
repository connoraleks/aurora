-- Undo two wrong answers of the last cover check (20270405000800), and ask again for the ones
-- picked the same way.
--
-- For a tiny cover the check took any other picture of the same edition, without comparing the
-- art. Kafka on the Shore got a phone's screenshot somebody had added to it on Open Library. The
-- check now takes only the same art. It had also renamed "A Short Stay in Hell" to "Short Stay
-- in Hell"; it no longer drops a title's first "A" or "The".

update public.books
set cover_url = 'https://covers.openlibrary.org/b/id/15090190-L.jpg'
where cover_url = 'https://covers.openlibrary.org/b/id/14958673-L.jpg';

update public.work_covers
set cover_url = 'https://covers.openlibrary.org/b/id/15090190-L.jpg'
where cover_url = 'https://covers.openlibrary.org/b/id/14958673-L.jpg';

update public.books
set title = 'A Short Stay in Hell'
where open_library_id = 'OL16653954W' and title = 'Short Stay in Hell';

-- Harry Potter and the Goblet of Fire, Imagine Me, and the suggestions that changed.
with again as (
  select 'https://covers.openlibrary.org/b/id/' || id || '-L.jpg' as url
  from unnest(array[15245598, 9363194, 239829, 946109, 7160877, 7262995, 8539225, 11275353, 15771048]) as id
), books as (
  update public.books b
  set cover_checked_at = null
  from again
  where b.cover_url = again.url and b.merged_into is null
  returning b.open_library_id
)
update public.work_covers w
set checked_at = null
where w.cover_url in (select url from again)
   or w.open_library_id in (select open_library_id from books);
