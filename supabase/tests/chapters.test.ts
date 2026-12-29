import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string; // has the book on their shelf
let stranger: string; // doesn't
let bookId: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("reader@example.com");
  stranger = await db.createUser("stranger@example.com");
  bookId = await db.as(reader, async (q) => {
    const [row] = await q<{ id: string }>("select public.upsert_book('Dune') as id");
    return row.id;
  });
  await db.as(reader, (q) => q("insert into public.user_books (book_id, status) values ($1, 'reading')", [bookId]));
});

afterAll(async () => {
  await db?.close();
});

const setChapters = (user: string | null, kind: string, chapters: unknown, source = "manual", seconds: number | null = null, asin: string | null = null) =>
  db.as(user, async (q) => {
    const [row] = await q<{ n: number }>("select public.set_book_chapters($1, $2, $3::jsonb, $4, $5, $6) as n", [
      bookId,
      kind,
      JSON.stringify(chapters),
      source,
      seconds,
      asin,
    ]);
    return row.n;
  });

describe("set_book_chapters", () => {
  it("saves a text list and an audio list side by side", async () => {
    expect(await setChapters(reader, "text", [{ title: "Book One", start: 0 }, { title: "Chapter 1", start: 1.5 }, { title: "Chapter 2", start: 9.25 }], "epub")).toBe(3);
    expect(
      await setChapters(reader, "audio", [{ title: "Opening Credits", start: 0 }, { title: "Chapter 1", start: 31 }, { title: "Chapter 2", start: 3600 }], "audnexus", 75600, "B002V1OF70"),
    ).toBe(3);

    const rows = await db.as(stranger, (q) =>
      q<{ kind: string; idx: number; title: string; start_percent: string | null; start_seconds: number | null }>(
        "select kind, idx, title, start_percent, start_seconds from public.book_chapters where book_id = $1 order by kind, idx",
        [bookId],
      ),
    );
    expect(rows).toHaveLength(6);
    expect(rows[0]).toMatchObject({ kind: "audio", idx: 0, title: "Opening Credits", start_seconds: 0, start_percent: null });
    expect(rows[5]).toMatchObject({ kind: "text", idx: 2, start_percent: "9.250" });

    const [book] = await db.admin("select audio_seconds, audible_asin, text_chapters_source, audio_chapters_source from public.books where id = $1", [bookId]);
    expect(book).toEqual({ audio_seconds: 75600, audible_asin: "B002V1OF70", text_chapters_source: "epub", audio_chapters_source: "audnexus" });
  });

  it("replaces a list rather than appending", async () => {
    await setChapters(reader, "text", [{ title: "One", start: 0 }, { title: "Two", start: 50 }]);
    const [{ n }] = await db.admin<{ n: string }>("select count(*) as n from public.book_chapters where book_id = $1 and kind = 'text'", [bookId]);
    expect(Number(n)).toBe(2);
    const [book] = await db.admin("select text_chapters_source from public.books where id = $1", [bookId]);
    expect(book.text_chapters_source).toBe("manual");
  });

  it("only lets readers of the book write, and never signed-out callers", async () => {
    await expect(setChapters(stranger, "text", [{ title: "Vandal", start: 0 }])).rejects.toThrow(/shelf/);
    await expect(setChapters(null, "text", [])).rejects.toThrow();
    await expect(db.as(reader, (q) => q("insert into public.book_chapters (book_id, kind, idx, title, start_percent) values ($1, 'text', 9, 'x', 1)", [bookId]))).rejects.toThrow();
  });

  it("rejects starts out of order, past the end, or without a runtime", async () => {
    await expect(setChapters(reader, "text", [{ title: "A", start: 10 }, { title: "B", start: 5 }])).rejects.toThrow(/order/);
    await expect(setChapters(reader, "text", [{ title: "A", start: 101 }])).rejects.toThrow();
    await expect(setChapters(reader, "audio", [{ title: "A", start: 0 }])).rejects.toThrow(/length/);
    await expect(setChapters(reader, "audio", [{ title: "A", start: 500 }], "manual", 100)).rejects.toThrow(/end/);
    await expect(setChapters(reader, "audio", [{ title: "A", start: 0 }], "epub", 100)).rejects.toThrow(/source/);
  });

  it("clears a list with an empty array", async () => {
    expect(await setChapters(reader, "text", [])).toBe(0);
    const [book] = await db.admin("select text_chapters_source from public.books where id = $1", [bookId]);
    expect(book.text_chapters_source).toBeNull();
  });
});

describe("audio chapters looked up by the website", () => {
  const due = (id: string) =>
    db.asServer((q) => q<{ id: string }>("select id from public.audio_chapters_due($1)", [id]));
  const save = (id: string, chapters: unknown, seconds: number | null, asin: string | null) =>
    db.asServer(async (q) => {
      const [row] = await q<{ n: number }>("select public.save_found_audio_chapters($1, $2::jsonb, $3, $4) as n", [
        id,
        JSON.stringify(chapters),
        seconds,
        asin,
      ]);
      return row.n;
    });
  let other: string;

  beforeAll(async () => {
    other = await db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>("select public.upsert_book('Yumi and the Nightmare Painter') as id");
      return row.id;
    });
    await db.as(reader, (q) => q("insert into public.user_books (book_id, status) values ($1, 'reading')", [other]));
  });

  it("only the server can ask or save", async () => {
    await expect(db.as(reader, (q) => q("select * from public.audio_chapters_batch(5)"))).rejects.toThrow(
      /permission denied/,
    );
    await expect(
      db.as(reader, (q) => q("select public.save_found_audio_chapters($1, '[]'::jsonb, null, null)", [other])),
    ).rejects.toThrow(/permission denied/);
  });

  it("lists shelved books without audio chapters, and saves what it finds once", async () => {
    const batch = await db.asServer((q) => q<{ id: string }>("select id from public.audio_chapters_batch(50)"));
    expect(batch.map((b) => b.id)).toContain(other);
    expect(
      await save(
        other,
        [
          { title: "Opening Credits", start: 0 },
          { title: "Chapter 01", start: 33 },
          { title: "Chapter 02", start: 632 },
        ],
        53013,
        "B0D18CT2VY",
      ),
    ).toBe(3);
    expect(await due(other)).toEqual([]);
    const [book] = await db.asServer((q) =>
      q<{ audio_chapters_source: string; audio_seconds: number; audible_asin: string }>(
        "select audio_chapters_source, audio_seconds, audible_asin from public.books where id = $1",
        [other],
      ),
    );
    expect(book).toEqual({ audio_chapters_source: "audnexus", audio_seconds: 53013, audible_asin: "B0D18CT2VY" });
  });

  it("lets the server save a length alone, for a recording without chapters", async () => {
    const [egg] = await db.as(reader, (q) => q<{ id: string }>("select public.upsert_book('The Egg') as id"));
    expect(await save(egg.id, [], null, null)).toBe(0);
    const set = (seconds: number) =>
      db.asServer((q) => q("update public.books set audio_seconds = $2 where id = $1 and audio_seconds is null returning id", [egg.id, seconds]));
    expect(await set(480)).toHaveLength(1);
    expect(await set(900)).toHaveLength(0);
  });

  it("never replaces a list someone saved", async () => {
    // Dune has a hand-typed audio list from the tests above.
    const before = await db.asServer((q) =>
      q<{ n: string }>("select count(*) as n from public.book_chapters where book_id = $1 and kind = 'audio'", [
        bookId,
      ]),
    );
    expect(
      await save(
        bookId,
        [
          { title: "A", start: 0 },
          { title: "B", start: 10 },
          { title: "C", start: 20 },
        ],
        100,
        null,
      ),
    ).toBe(0);
    const after = await db.asServer((q) =>
      q<{ n: string }>("select count(*) as n from public.book_chapters where book_id = $1 and kind = 'audio'", [
        bookId,
      ]),
    );
    expect(after).toEqual(before);
  });

  it("marks a book with nothing found as looked up, and refuses a list out of order", async () => {
    const id = await db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>("select public.upsert_book('An Obscure Pamphlet') as id");
      return row.id;
    });
    expect(await due(id)).toHaveLength(1);
    expect(await save(id, [], null, null)).toBe(0);
    expect(await due(id)).toEqual([]);
    await expect(
      save(
        id,
        [
          { title: "A", start: 50 },
          { title: "B", start: 10 },
        ],
        100,
        null,
      ),
    ).rejects.toThrow(/in order/);
  });
});
