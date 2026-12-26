-- Takes wrong genre labels off 17 books (Connor's yes, 2026-12-26).
--
-- Open Library keeps one subject list for every edition of a book, so novels were labeled by
-- their comic adaptation (Graphic novels) or stage version (Plays); "Time travel" and "Space
-- travel" read as Travel, and "Business intelligence" as Business. src/domain/genres.ts no
-- longer makes those mistakes, but a book's genres are looked up once and kept, so the saved
-- labels need taking off here. Each book keeps its other genres, in order. The list below is
-- also the record of what was removed. A database without these books is left as it is.

update public.books b
set subjects = (
  select array_agg(t.slug order by t.ord)
  from unnest(b.subjects) with ordinality as t (slug, ord)
  where t.slug <> all (wrong.labels)
)
from (values
  ('0c7354b2-e434-4c3e-94e5-6874be4fd0a3'::uuid, array['graphic-novels', 'travel']), -- The Time Machine
  ('65c7e497-7b2a-488e-a59b-ad7c46645491', array['graphic-novels']), -- American Gods
  ('5ebddad9-da42-4930-9467-990dc86614c5', array['graphic-novels']), -- Jane Eyre
  ('93e523c9-0581-416e-a773-352b5222053b', array['graphic-novels']), -- Sapiens
  ('a54f576d-9188-4f75-8e21-bfc44f8277b7', array['graphic-novels']), -- The Great Gatsby
  ('062db13c-fdc2-46b9-916a-6e17dbd9a2a1', array['graphic-novels']), -- The Hobbit
  ('5fb38503-acdc-43a5-a17b-ed1e977db5b8', array['graphic-novels']), -- The War of the Worlds
  ('f58e19e5-616e-4dc2-a5ba-9cc4ecdc956e', array['graphic-novels']), -- Treasure Island
  ('520ea177-d27c-43d9-978f-d385ce6f2873', array['travel']), -- 11/22/63
  ('ef8a6793-29a1-4ba1-bd95-fb9f4bef0057', array['travel']), -- 2001
  ('548118f8-1955-4ce7-9ec4-e35b534990fe', array['travel']), -- I'm Thinking of Ending Things
  ('23781f82-3205-4fbf-938a-64c4f61670f8', array['plays']), -- Animal Farm
  ('5a2a7f23-1590-49c3-a417-f3e913dbdab0', array['plays']), -- Hyperion
  ('03d65b30-939c-4325-83f1-9e18d68290ad', array['plays']), -- Moby Dick
  ('e35b4f50-b69e-44b8-ab3b-4aee350d507d', array['plays']), -- Pride and Prejudice
  ('f3c2b00b-ba83-4f28-9b41-bab0b0b34dfd', array['plays']), -- The Shining
  ('7adabf70-9916-41c7-8dc7-5f0a60a2f15a', array['business']) -- Neuromancer
) as wrong (id, labels)
where b.id = wrong.id
  and b.subjects && wrong.labels
  -- Never leave a book with no genre at all.
  and not b.subjects <@ wrong.labels;
