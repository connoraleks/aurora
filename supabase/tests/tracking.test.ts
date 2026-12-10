import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let stranger: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("goal-reader@example.com");
  friend = await db.createUser("goal-friend@example.com");
  stranger = await db.createUser("goal-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [
    reader,
    friend,
  ]);
});

afterAll(async () => {
  await db?.close();
});

describe("reading goals", () => {
  it("lets a reader set and change their own goal", async () => {
    await db.as(reader, (q) => q("insert into public.reading_goals (year, books) values (2027, 24)"));
    await db.as(reader, (q) =>
      q(
        "insert into public.reading_goals (year, books) values (2027, 30) on conflict (user_id, year) do update set books = excluded.books",
      ),
    );
    const rows = await db.as(reader, (q) => q("select books from public.reading_goals where user_id = $1", [reader]));
    expect(rows).toEqual([{ books: 30 }]);
  });

  it("shows goals to friends but not strangers, and only the owner can write", async () => {
    expect(
      await db.as(friend, (q) => q("select books from public.reading_goals where user_id = $1", [reader])),
    ).toHaveLength(1);
    expect(
      await db.as(stranger, (q) => q("select books from public.reading_goals where user_id = $1", [reader])),
    ).toHaveLength(0);
    await expect(
      db.as(friend, (q) => q("insert into public.reading_goals (user_id, year, books) values ($1, 2028, 5)", [reader])),
    ).rejects.toThrow();
    const updated = await db.as(friend, (q) =>
      q("update public.reading_goals set books = 1 where user_id = $1 returning books", [reader]),
    );
    expect(updated).toHaveLength(0);
  });

  it("rejects silly targets", async () => {
    await expect(
      db.as(reader, (q) => q("insert into public.reading_goals (year, books) values (2029, 0)")),
    ).rejects.toThrow();
  });
});

describe("finishing a book", () => {
  it("records the finish date and 100% when only the status changes", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ('Done Deal') returning id");
    const [entry] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status, progress_percent) values ($1, 'reading', 62) returning id", [
        book.id,
      ]),
    );
    const [row] = await db.as(reader, (q) =>
      q<{ finished_on: string | null; progress_percent: string }>(
        "update public.user_books set status = 'finished' where id = $1 returning finished_on::text, progress_percent::text",
        [entry.id],
      ),
    );
    expect(row.finished_on).not.toBeNull();
    expect(Number(row.progress_percent)).toBe(100);
  });

  it("keeps a finish date the client chose", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ('Back Then') returning id");
    const [row] = await db.as(reader, (q) =>
      q<{ finished_on: string }>(
        "insert into public.user_books (book_id, status, finished_on) values ($1, 'finished', '2027-03-01') returning finished_on::text",
        [book.id],
      ),
    );
    expect(row.finished_on).toBe("2027-03-01");
  });

  it("marks a past read finished on an earlier date, or with no date", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ('Long Ago') returning id");
    const [entry] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status, started_on) values ($1, 'reading', current_date) returning id", [
        book.id,
      ]),
    );
    const read = () =>
      db.admin<{ status: string; p: number; finished_on: string | null; started_on: string | null }>(
        "select status, progress_percent::float as p, finished_on::text, started_on::text from public.user_books where id = $1",
        [entry.id],
      );

    await db.as(reader, (q) => q("select public.finish_book_earlier($1, '2019-06-01')", [entry.id]));
    expect(await read()).toEqual([{ status: "finished", p: 100, finished_on: "2019-06-01", started_on: null }]);

    // Already finished: changing to "don't remember" clears the date rather than using today.
    await db.as(reader, (q) => q("select public.finish_book_earlier($1, null)", [entry.id]));
    expect((await read())[0].finished_on).toBeNull();
  });

  it("won't finish someone else's book or a future date", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ('Not Yours') returning id");
    const [entry] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [book.id]),
    );
    await expect(db.as(stranger, (q) => q("select public.finish_book_earlier($1, null)", [entry.id]))).rejects.toThrow(
      /not your shelf entry/,
    );
    await expect(
      db.as(reader, (q) => q("select public.finish_book_earlier($1, current_date + 2)", [entry.id])),
    ).rejects.toThrow(/future/);
  });
});

describe("reviews", () => {
  it("lets readers rate and review their own shelf entry, visible to friends only", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ('Review Me') returning id");
    const [entry] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'finished') returning id", [book.id]),
    );
    const [saved] = await db.as(reader, (q) =>
      q<{ reviewed_at: string | null }>(
        "update public.user_books set rating = 9, review = 'Loved it', moods = '{dark,tense}', pace = 'fast' where id = $1 returning reviewed_at",
        [entry.id],
      ),
    );
    expect(saved.reviewed_at).not.toBeNull();

    expect(await db.as(friend, (q) => q("select review from public.user_books where id = $1", [entry.id]))).toEqual([{ review: "Loved it" }]);
    expect(await db.as(stranger, (q) => q("select review from public.user_books where id = $1", [entry.id]))).toHaveLength(0);
    expect(await db.as(friend, (q) => q("update public.user_books set review = 'meh' where id = $1 returning id", [entry.id]))).toHaveLength(0);
  });

  it("only accepts known moods", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ('Moody') returning id");
    await expect(
      db.as(reader, (q) => q("insert into public.user_books (book_id, moods) values ($1, '{spooky}')", [book.id])),
    ).rejects.toThrow();
  });
});
