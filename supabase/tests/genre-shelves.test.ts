import { readFileSync } from "node:fs";
import { join } from "node:path";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
const books: Record<string, string> = {};

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("genre-reader@example.com");
  friend = await db.createUser("genre-friend@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
  const rows = await db.admin<{ id: string; title: string }>(
    `insert into public.books (title, subjects, subjects_checked_at, comic_kind) values
       ('Never checked', '{}', null, null),
       ('Has genres', '{fantasy}', now(), null),
       ('Checked lately, none found', '{}', now() - interval '3 days', null),
       ('Checked long ago, none found', '{}', now() - interval '45 days', null),
       ('A comic', '{}', null, 'issue'),
       ('On nobody''s shelf', '{}', null, null)
     returning id, title`,
  );
  for (const row of rows) books[row.title] = row.id;
  const shelved = Object.entries(books).filter(([title]) => title !== "On nobody's shelf");
  await db.as(reader, (q) =>
    q(`insert into public.user_books (book_id, status) select unnest($1::uuid[]), 'finished'`, [shelved.map(([, id]) => id)]),
  );
});

afterAll(async () => {
  await db?.close();
});

describe("a reader's own genre for their copy", () => {
  const ownGenre = (viewer: string) =>
    db.as(viewer, (q) => q<{ own_genre: string | null }>("select own_genre from public.user_books where book_id = $1", [books["Has genres"]]));

  it("takes a genre from the list and nothing else", async () => {
    await db.as(reader, (q) => q("update public.user_books set own_genre = 'horror' where book_id = $1", [books["Has genres"]]));
    expect(await ownGenre(reader)).toEqual([{ own_genre: "horror" }]);
    await expect(db.as(reader, (q) => q("update public.user_books set own_genre = 'vibes' where book_id = $1", [books["Has genres"]]))).rejects.toThrow();
    // The book itself keeps the catalog's genres for everyone else.
    expect(await db.admin("select subjects from public.books where id = $1", [books["Has genres"]])).toEqual([{ subjects: ["fantasy"] }]);
  });

  it("shows on their profile's shelf, and only they can change it", async () => {
    expect(await ownGenre(friend)).toEqual([{ own_genre: "horror" }]);
    const viaProfile = await db.as(friend, (q) =>
      q<{ own_genre: string | null }>("select own_genre from public.profile_shelf($1) where book_id = $2", [reader, books["Has genres"]]),
    );
    expect(viaProfile).toEqual([{ own_genre: "horror" }]);
    await db.as(friend, (q) => q("update public.user_books set own_genre = 'romance' where book_id = $1", [books["Has genres"]]));
    expect(await ownGenre(reader)).toEqual([{ own_genre: "horror" }]);
    await db.as(reader, (q) => q("update public.user_books set own_genre = null where book_id = $1", [books["Has genres"]]));
    expect(await ownGenre(reader)).toEqual([{ own_genre: null }]);
  });
});

describe("the genre catch-up job", () => {
  it("is the service's alone", async () => {
    await expect(db.as(reader, (q) => q("select * from public.genre_catch_up_batch(10)"))).rejects.toThrow();
    await expect(db.as(reader, (q) => q("select public.genre_catch_up_save($1, '{fantasy}')", [books["Never checked"]]))).rejects.toThrow();
  });

  it("hands out shelved books with no genres: never checked first, then ones checked over 30 days ago", async () => {
    const batch = await db.admin<{ id: string; title: string }>("select id, title from public.genre_catch_up_batch(10)");
    const mine = batch.filter((b) => Object.values(books).includes(b.id)).map((b) => b.title);
    expect(mine).toEqual(["Never checked", "Checked long ago, none found"]);
    const one = await db.admin<{ id: string }>("select id from public.genre_catch_up_batch(1)");
    expect(one).toHaveLength(1);
  });

  it("saves what a lookup found, keeping only genres from the list", async () => {
    await db.admin("select public.genre_catch_up_save($1, '{science-fiction,steampunk,adventure}')", [books["Never checked"]]);
    const [saved] = await db.admin<{ subjects: string[]; checked: boolean }>(
      "select subjects, subjects_checked_at is not null as checked from public.books where id = $1",
      [books["Never checked"]],
    );
    expect(saved).toEqual({ subjects: ["science-fiction", "adventure"], checked: true });
  });

  it("remembers that nothing was found, and leaves a book that has genres alone", async () => {
    await db.admin("select public.genre_catch_up_save($1, '{}')", [books["Checked long ago, none found"]]);
    const batch = await db.admin<{ id: string }>("select id from public.genre_catch_up_batch(200)");
    expect(batch.filter((b) => Object.values(books).includes(b.id))).toEqual([]);
    await db.admin("select public.genre_catch_up_save($1, '{romance}')", [books["Has genres"]]);
    expect(await db.admin("select subjects from public.books where id = $1", [books["Has genres"]])).toEqual([{ subjects: ["fantasy"] }]);
  });
});

describe("a profile arranged by genre", () => {
  it("is one of the arrangements a reader can choose", async () => {
    await db.as(reader, (q) =>
      q(
        `insert into public.user_settings (bookcase_arrange, bookcase_pinned) values ('genre', '{genre-fantasy}')
         on conflict (user_id) do update set bookcase_arrange = excluded.bookcase_arrange, bookcase_pinned = excluded.bookcase_pinned`,
      ),
    );
    expect(await db.as(friend, (q) => q("select arrange, pinned from public.profile_bookcase($1)", [reader]))).toEqual([
      { arrange: "genre", pinned: ["genre-fantasy"] },
    ]);
  });
});

describe("taking wrong genre labels off (20270327000100)", () => {
  it("removes only the wrong labels, keeps the order, and touches no other book", async () => {
    const sql = readFileSync(join(__dirname, "../migrations/20270327000100_wrong_genre_labels.sql"), "utf8");
    await db.admin(
      `insert into public.books (id, title, subjects) values
         ('0c7354b2-e434-4c3e-94e5-6874be4fd0a3', 'The Time Machine', '{science-fiction,graphic-novels,travel,dystopian}'),
         ('93e523c9-0581-416e-a773-352b5222053b', 'Sapiens', '{graphic-novels,history,science,psychology}'),
         ('00000000-0000-4000-8000-000000000481', 'A real graphic novel', '{graphic-novels,travel}')`,
    );
    await db.admin(sql);
    await db.admin(sql); // A second run changes nothing.
    expect(
      await db.admin("select title, subjects from public.books where title in ('The Time Machine', 'Sapiens', 'A real graphic novel') order by title"),
    ).toEqual([
      { title: "A real graphic novel", subjects: ["graphic-novels", "travel"] },
      { title: "Sapiens", subjects: ["history", "science", "psychology"] },
      { title: "The Time Machine", subjects: ["science-fiction", "dystopian"] },
    ]);
  });
});
