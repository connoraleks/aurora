-- Re-check books still saved under a non-Latin title.
--
-- The first pass (20261214000300) compared titles by their Latin letters only, so a
-- Cyrillic title looked empty and most of those books were checked without being renamed.
-- The comparison now keeps every script's letters; clear the check so the next reader who
-- opens Home or Shelf gives these books their title in that reader's language.
update public.books set cover_checked_at = null where title !~ '[A-Za-z]';
