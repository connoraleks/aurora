import { readFileSync } from "node:fs";
import { join } from "node:path";
import { afterAll, beforeAll, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// The clean-up runs on an empty database in tests, so run it again over rows like the live ones.
const CLEAN_UP = readFileSync(join(__dirname, "..", "migrations", "20270413000100_subtitle_language.sql"), "utf8");

let db: TestDb;
beforeAll(async () => {
  db = await createTestDb();
});
afterAll(() => db.close());

it("replaces only the translations' subtitles, and forgets searches that list them", async () => {
  await db.admin(`insert into public.books (title, subtitle, authors, open_library_id) values
    ('The Waste Lands', 'As Terras Devastadas', '{Stephen King}', 'OL81625W'),
    ('Perfume', 'My own words', '{Patrick Süskind}', 'OL10834W'),
    ('As Terras Devastadas', 'As Terras Devastadas', '{Stephen King}', null)`);
  await db.admin(`insert into public.book_titles (key, lang, title, subtitle, authors, open_library_id, search_key) values
    ('eng|ol:OL52456W', 'eng', 'Faust', 'Der Tragödie erster Teil', '{Goethe}', 'OL52456W', 'faust goethe'),
    ('ger|ol:OL52456W', 'ger', 'Faust', 'Der Tragödie erster Teil', '{Goethe}', 'OL52456W', 'faust goethe')`);
  await db.admin(`insert into public.book_search_cache (key, results) values
    ('eng|faust', '[{"title":"Dune"},{"openLibraryId":"OL52456W","subtitle":"Der Tragödie erster Teil"}]'),
    ('eng|dune', '[{"openLibraryId":"OL893415W","subtitle":null}]'),
    ('_seed|popular', '{"page":3}')`);

  await db.admin(CLEAN_UP);

  expect(await db.admin("select title, subtitle from public.books order by title collate \"C\"")).toEqual([
    { title: "As Terras Devastadas", subtitle: "As Terras Devastadas" },
    { title: "Perfume", subtitle: "My own words" },
    { title: "The Waste Lands", subtitle: "The Dark Tower III" },
  ]);
  expect(await db.admin("select lang, subtitle from public.book_titles order by lang")).toEqual([
    { lang: "eng", subtitle: null },
    { lang: "ger", subtitle: "Der Tragödie erster Teil" },
  ]);
  expect(await db.admin("select key from public.book_search_cache order by key collate \"C\"")).toEqual([{ key: "_seed|popular" }, { key: "eng|dune" }]);
});
