-- Profile themes reach the whole page (thread "Build MySpace-style profiles", 2026-12-15).
-- A new backdrop, 'cover': the page glows with the colors of your theme book's cover (or,
-- without one, your first Top 8 book), like Home does with the book you're reading. The
-- page picks the book; the database only has to accept the choice.

alter table public.profile_pages drop constraint profile_pages_backdrop;
alter table public.profile_pages add constraint profile_pages_backdrop
  check (backdrop in ('glow', 'cover', 'library', 'rain', 'night', 'meadow', 'sunset'));
