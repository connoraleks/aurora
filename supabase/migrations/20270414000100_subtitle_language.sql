-- English books in the shared catalog that carry a translation's subtitle: The Waste Lands said
-- "As Terras Devastadas". New ones are kept out by workSubtitle() (src/domain/work-language.ts);
-- these were saved before it. Each row lists the subtitle it had (to put back) and the one the
-- English edition has, if any, on 2026-12-30. A row that says anything else by now is left alone.
with fixes (open_library_id, was, english) as (values
  ('OL81625W', 'As Terras Devastadas', 'The Dark Tower III'),
  ('OL10834W', 'Die Geschichte eines Mörders', 'the story of a murderer'),
  ('OL98130W', 'Ein Buch für Alle und Keinen', 'a book for all and none'),
  ('OL16251390W', 'Auschwitz und die deutschen Pläne für eine neue europäische Ordnung', 'Auschwitz and the logic of destruction'),
  ('OL16085155W', 'Lecciones de liderazgo', null),
  ('OL52456W', 'Der Tragödie erster Teil', null),
  ('OL8215661W', 'ROMANCE DAWN —冒険の夜明け—', null),
  ('OL27679682W', 'La versión de Flor : Libro I', null),
  ('OL2693772W', 'la cara oculta del imperialismo americano', null),
  ('OL1715325W', 'ou le Souvenir d''enfance', null),
  ('OL26860869W', 'ou O Prometeu Moderno', null),
  ('OL15318W', 'récits', null),
  ('OL27679774W', 'Die Königin der Hölle', null)
),
books as (
  update public.books b set subtitle = f.english
    from fixes f where b.open_library_id = f.open_library_id and b.subtitle = f.was
),
titles as (
  update public.book_titles t set subtitle = f.english
    from fixes f where t.open_library_id = f.open_library_id and t.lang = 'eng' and t.subtitle = f.was
)
-- Saved searches that still list one of them are asked again.
delete from public.book_search_cache c
  using fixes f
  where c.results @> jsonb_build_array(jsonb_build_object('openLibraryId', f.open_library_id, 'subtitle', f.was));
