-- Library "Sort by Series": a reader can fix which series their copy belongs to.
--
-- Series normally come from the catalog (a Hardcover import fills books.series_*) or are
-- guessed from the title ("Mistborn #2"). When that is wrong or missing, the reader sets
-- it for their own copy here. It never changes the book for anyone else.
--
-- own_series_name: null = use the catalog / title guess; '' = "not in a series";
-- anything else = the series this copy belongs to, with own_series_position its number.

alter table public.user_books
  add column own_series_name text,
  add column own_series_position numeric(6, 2),
  add constraint user_books_series_name_length check (own_series_name is null or char_length(own_series_name) <= 120),
  add constraint user_books_series_position check (own_series_position is null or (own_series_position > 0 and own_series_position < 10000)),
  add constraint user_books_series_position_needs_name check (own_series_position is null or char_length(coalesce(own_series_name, '')) > 0);
