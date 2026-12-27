-- An automatic cover that is a scan of a library's copy (dark, with barcodes and "Withdrawn"
-- stickers) now gives way to a clean picture of the same edition. Look again at the covers
-- where Open Library has one, measured 2026-12-27: 12 library books and 3 suggestions. A named
-- list, not every cover, so no other book changes. Covers a reader or club chose or uploaded
-- live on user_books / club_books and are untouched. Suggestions show the search's cover until
-- the cover job has looked (every 10 minutes).
with scanned as (
  select 'https://covers.openlibrary.org/b/id/' || id || '-L.jpg' as url
  from unnest(array[
    7890961,  -- Slaughterhouse-Five
    8294024,  -- The Wise Man's Fear
    8742075,  -- A Storm of Swords
    13011707, -- The Lightning Thief
    14315052, -- The Perks of Being a Wallflower
    14651716, -- The Drawing of the Three
    14652972, -- Doctor Sleep
    14652974, -- 11/22/63
    14654816, -- Different Seasons
    14655691, -- Pet Sematary
    14657151, -- Mr. Mercedes
    14658216, -- Oathbringer
    14658334, -- Words of Radiance
    14658361, -- Rhythm of War
    15153571  -- To Kill a Mockingbird
  ]) as id
), suggested as (
  update public.work_covers set checked_at = null
  where cover_url in (select url from scanned)
)
update public.books set cover_checked_at = null
where cover_url in (select url from scanned);
