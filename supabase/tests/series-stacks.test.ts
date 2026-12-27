import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { seriesKey } from "../../src/domain/discovery";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("series-reader@example.com");
  friend = await db.createUser("series-friend@example.com");
});

afterAll(async () => {
  await db?.close();
});

beforeEach(async () => {
  await db.admin("delete from public.user_books");
  await db.admin("delete from public.book_stacks");
  await db.admin("delete from public.books");
});

const book = async (title: string, series: string | null = null, extra: { checked?: string; comic?: string } = {}) =>
  (
    await db.admin<{ id: string }>(
      `insert into public.books (title, authors, series_name, comic_kind, series_checked_at)
       values ($1, '{Matt Dinniman}', $2, $3::public.comic_kind, now() - $4::interval) returning id`,
      [title, series, extra.comic ?? null, extra.checked ?? null],
    )
  )[0].id;
const add = async (user: string, bookId: string, status = "finished") =>
  (await db.as(user, (q) => q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, $2) returning id", [bookId, status])))[0].id;
const stack = async (user: string, entries: string[], name: string) =>
  (await db.as(user, (q) => q<{ id: string }>("select public.stack_books($1, $2) as id", [entries, name])))[0].id;
const setStatus = (user: string, entry: string, status: string) =>
  db.as(user, (q) => q<{ stack_id: string | null }>("update public.user_books set status = $2 where id = $1 returning stack_id", [entry, status]));
const stackOf = async (entry: string) =>
  (await db.admin<{ stack_id: string | null }>("select stack_id from public.user_books where id = $1", [entry]))[0].stack_id;

/** Two read Dungeon Crawler Carl books in one stack. */
async function carl(name = "Dungeon Crawler Carl", series: string | null = "Dungeon Crawler Carl", user = reader) {
  const one = await add(user, await book("Dungeon Crawler Carl", series));
  const two = await add(user, await book("Carl’s Doomsday Scenario", series));
  return { id: await stack(user, [one, two], name), one, two };
}

describe("a series' key", () => {
  it("is the same in the database as in the apps", async () => {
    const names = ["Dungeon Crawler Carl", "The Dark Tower Series", "Remembrance of Earth’s Past", "The Twilight Saga", "Les Misérables", "A Court of Thorns & Roses", "Sagas of Old", "Chronicle X"];
    const rows = await db.admin<{ key: string }>("select app.series_key(n) as key from unnest($1::text[]) with ordinality as t(n, i) order by i", [names]);
    expect(rows.map((r) => r.key)).toEqual(names.map(seriesKey));
    expect(await db.admin("select app.series_key('The Series') as a, app.series_key('') as b, app.series_key(null) as c")).toEqual([{ a: null, b: null, c: null }]);
  });
});

describe("a book you finish", () => {
  it("joins the stack of its series, last in it, and the update says so at once", async () => {
    const s = await carl("My favorites");
    const next = await add(reader, await book("The Butcher’s Masquerade", "Dungeon Crawler Carl"), "reading");
    expect(await stackOf(next)).toBeNull();
    expect(await setStatus(reader, next, "finished")).toEqual([{ stack_id: s.id }]);
    expect(await db.admin("select stack_position from public.user_books where id = $1", [next])).toEqual([{ stack_position: 0 }]);
  });

  it("joins a stack named after the series even when its other books' series isn't known", async () => {
    const s = await carl("Dungeon Crawler Carl", null);
    expect(await stackOf(await add(reader, await book("The Butcher’s Masquerade", "The Dungeon Crawler Carl Series")))).toBe(s.id);
  });

  it("stays on its own beside a mixed stack, a stack of unread books, or no series", async () => {
    const s = await carl("Favorites");
    const other = await add(reader, await book("Piranesi"));
    await db.as(reader, (q) => q("select public.stack_books($1, null, $2)", [[other], s.id]));
    const want = [await add(reader, await book("Dune", "Dune"), "want_to_read"), await add(reader, await book("Dune Messiah", "Dune"), "want_to_read")];
    await stack(reader, want, "Dune");
    expect(await stackOf(await add(reader, await book("The Butcher’s Masquerade", "Dungeon Crawler Carl")))).toBeNull();
    expect(await stackOf(await add(reader, await book("Children of Dune", "Dune")))).toBeNull();
    expect(await stackOf(await add(reader, await book("Kaiju: Battlefield Surgeon")))).toBeNull();
  });

  it("never joins someone else's stack", async () => {
    await carl();
    expect(await stackOf(await add(friend, await book("The Butcher’s Masquerade", "Dungeon Crawler Carl")))).toBeNull();
  });

  it("stays out once it is taken out, until it is finished again", async () => {
    const s = await carl();
    const bookId = await book("The Butcher’s Masquerade", "Dungeon Crawler Carl");
    const next = await add(reader, bookId);
    expect(await stackOf(next)).toBe(s.id);
    await db.as(reader, (q) => q("update public.user_books set stack_id = null where id = $1", [next]));
    await db.as(reader, (q) => q("update public.user_books set rating = 5, finished_on = '2025-02-01' where id = $1", [next]));
    expect(await stackOf(next)).toBeNull();
    await setStatus(reader, next, "reading");
    await setStatus(reader, next, "finished");
    expect(await stackOf(next)).toBe(s.id);
  });

  it("follows the reader's own series for their copy", async () => {
    const s = await carl();
    const mine = await add(reader, await book("A side story"));
    await db.as(reader, (q) => q("update public.user_books set own_series_name = 'Dungeon Crawler Carl' where id = $1", [mine]));
    expect(await stackOf(mine)).toBe(s.id);
    const not = await add(reader, await book("The Butcher’s Masquerade", "Dungeon Crawler Carl"), "reading");
    await db.as(reader, (q) => q("update public.user_books set own_series_name = '' where id = $1", [not]));
    await setStatus(reader, not, "finished");
    expect(await stackOf(not)).toBeNull();
  });
});

describe("learning a book's series", () => {
  it("puts copies already read into their readers' stacks, without counting as an update to them", async () => {
    const mine = await carl("Dungeon Crawler Carl", null);
    const theirs = await carl("Carl", "Dungeon Crawler Carl", friend);
    const bookId = await book("The Butcher’s Masquerade");
    const [a, b] = [await add(reader, bookId), await add(friend, bookId)];
    const updated = () => db.admin("select updated_at from public.user_books where id = any($1) order by id", [[a, b]]);
    const before = await updated();
    await db.asServer((q) => q("update public.books set series_name = 'Dungeon Crawler Carl', series_position = 5 where id = $1", [bookId]));
    expect([await stackOf(a), await stackOf(b)]).toEqual([mine.id, theirs.id]);
    expect(await updated()).toEqual(before);
  });

  it("leaves alone a copy that isn't read or that the reader filed under another series", async () => {
    await carl();
    const bookId = await book("The Butcher’s Masquerade");
    const reading = await add(reader, bookId, "reading");
    const other = await book("Another");
    const filed = await add(reader, other);
    await db.as(reader, (q) => q("update public.user_books set own_series_name = 'Mine' where id = $1", [filed]));
    await db.admin("update public.books set series_name = 'Dungeon Crawler Carl' where id = any($1)", [[bookId, other]]);
    expect([await stackOf(reading), await stackOf(filed)]).toEqual([null, null]);
  });
});

describe("the series catch-up job", () => {
  it("is the service's alone", async () => {
    await expect(db.as(reader, (q) => q("select * from public.series_catch_up_batch(10)"))).rejects.toThrow();
    expect(await db.asServer((q) => q("select * from public.series_catch_up_batch(10)"))).toEqual([]);
  });

  it("hands out shelved books with no series: never checked first, read ones ahead", async () => {
    await add(reader, await book("Checked long ago", null, { checked: "45 days" }));
    await add(reader, await book("Checked lately", null, { checked: "3 days" }));
    await add(reader, await book("Being read"), "reading");
    await add(reader, await book("Read"));
    await add(reader, await book("Has one", "Dune"));
    await add(reader, await book("A comic", null, { comic: "issue" }));
    await book("On nobody's shelf");
    const titles = async (limit: number) => (await db.admin<{ title: string }>("select title from public.series_catch_up_batch($1)", [limit])).map((r) => r.title);
    expect(await titles(10)).toEqual(["Read", "Being read", "Checked long ago"]);
    expect(await titles(1)).toEqual(["Read"]);
  });
});

describe("counting the books of a series that are out", () => {
  const filed = (title: string, id: string | null, count: number | null, comic: string | null = null) =>
    db.admin(
      "insert into public.books (title, series_name, hardcover_series_id, series_count, comic_kind) values ($1, 'A series', $2, $3, $4::public.comic_kind)",
      [title, id, count, comic],
    );
  const due = async () => (await db.asServer((q) => q<{ hardcover_series_id: string }>("select * from public.series_to_count(10)"))).map((r) => r.hardcover_series_id);
  const save = (counts: unknown) => db.asServer((q) => q("select public.save_series_counts($1::jsonb)", [JSON.stringify(counts)]));
  const saved = () => db.admin("select title, series_count from public.books order by title");

  beforeEach(async () => {
    await db.admin("delete from app.series_counts");
  });

  it("is the service's alone", async () => {
    await expect(db.as(reader, (q) => q("select * from public.series_to_count(10)"))).rejects.toThrow();
    await expect(db.as(reader, (q) => q("select public.save_series_counts('[]')"))).rejects.toThrow();
    await expect(db.as(reader, (q) => q("select * from app.series_counts"))).rejects.toThrow();
  });

  it("gives every book of the series the number, then again after a week or for a new book", async () => {
    await filed("a", "7", 9);
    await filed("b", "7", null);
    await filed("c", "8", 3);
    await filed("d", null, null);
    await filed("e", "9", null, "issue");
    expect(await due()).toEqual(["7", "8"]);
    await save([{ id: "7", known: true, books_out: 8 }, { id: "8", known: false, books_out: null }]);
    expect(await saved()).toEqual([
      { title: "a", series_count: 8 },
      { title: "b", series_count: 8 },
      { title: "c", series_count: 3 },
      { title: "d", series_count: null },
      { title: "e", series_count: null },
    ]);
    expect(await due()).toEqual([]);
    await filed("f", "7", null);
    expect(await due()).toEqual(["7"]);
    await save([{ id: "7", known: true, books_out: null }]);
    expect(await due()).toEqual([]);
    await db.admin("update app.series_counts set counted_at = now() - interval '8 days' where hardcover_series_id = '8'");
    expect(await due()).toEqual(["8"]);
  });
});
