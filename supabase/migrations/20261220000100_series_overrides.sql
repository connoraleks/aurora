-- Library "Sort by Series": a reader can fix which series their copy belongs to.
--
-- Series normally come from the catalog (a Hardcover import fills books.series_*) or are
-- guessed from the title ("Mistborn #2"). When that is wrong or missing, the reader sets
-- it for their own copy here. It never changes the book for anyone else.
--
-- series_name: null = use the catalog / title guess; '' = "not in a series";
-- anything else = the series this copy belongs to, with series_position its number.

alter table public.user_books
  add column series_name text,
  add column series_position numeric(6, 2),
  add constraint user_books_series_name_length check (series_name is null or char_length(series_name) <= 120),
  add constraint user_books_series_position check (series_position is null or (series_position > 0 and series_position < 10000)),
  add constraint user_books_series_position_needs_name check (series_position is null or char_length(coalesce(series_name, '')) > 0);
