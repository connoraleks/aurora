-- Books wearing a tiny cover get another look.
--
-- The cover check never minded how small a picture was: Golden Son wore its ebook's 266x400
-- cover, blurry in the Cover widget, while its hardcover's 1684x2560 picture of the same art was
-- on Open Library too. The check now takes the bigger copy (src/lib/covers.ts).
--
-- Open Library gives sizes one cover at a time, so these are the pictures under 450 pixels tall
-- among our books on 2026-12-28 (first list) and among the books only suggested (second list).
-- Clearing the mark puts a book back in line; the ten-minute job, or its reader's next visit,
-- picks again. A cover a reader chose for their own copy is on their copy and stays.

with tiny(id) as (
  select unnest(array[
    291331, 7235415, 8152006, 12455001, 12811502, 13012357, 14303522, 14625690, 14654084,
    15090190, 15110807, 15164045, 15176333, 15223404, 15246117, 15351550, 15768069
  ])
), books as (
  update public.books b
  set cover_checked_at = null
  from tiny
  where b.cover_url = 'https://covers.openlibrary.org/b/id/' || tiny.id || '-L.jpg'
    and b.merged_into is null
  returning b.open_library_id
)
-- The kept answer would be taken over as it is.
update public.work_covers w
set checked_at = null
from books
where w.open_library_id = books.open_library_id;

update public.work_covers w
set checked_at = null
from unnest(array[
  34850, 239821, 488595, 4317989, 4807439, 5237125, 6373291, 6459260, 6676519, 6681015, 7253192,
  7262996, 7272428, 7912438, 8309510, 8693049, 9293925, 10107791, 12547364, 12649854, 12725949,
  12879889, 12949652, 13028938, 14646323, 14649438, 14796766, 15013530, 15095433, 15126833,
  15160369, 15285003
]) as tiny(id)
where w.cover_url = 'https://covers.openlibrary.org/b/id/' || tiny.id || '-L.jpg';
