-- Shelf edge: a third choice, for thin shelves that show each book's name instead of its rating,
-- so what stands under the books is the same all along a row.
--
--   labels  a board tall enough for a label under each book (what everyone has)
--   thin    a slim board, with each book's stars or progress on the page under it
--   names   a slim board, with each book's name on the page under it
--
-- The names match src/domain/shelf-look.ts and ios/Aurora/Domain/ShelfLook.swift. An app that
-- doesn't know this one draws labels. profile_bookcase() returns the column as it is.

alter table public.user_settings
  drop constraint user_settings_bookcase_edge,
  add constraint user_settings_bookcase_edge check (bookcase_edge in ('labels', 'thin', 'names'));
