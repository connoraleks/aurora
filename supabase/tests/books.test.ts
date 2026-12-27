import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let other: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("reader@example.com");
  other = await db.createUser("other@example.com");
});

afterAll(async () => {
  await db?.close();
});

const upsert = (user: string | null, args: unknown[]) =>
  db.as(user, async (q) => {
    const [row] = await q<{ id: string }>(
      "select public.upsert_book($1, $2, $3, $4, $5, $6, $7, $8, $9) as id",
      args,
    );
    return row.id;
  });

const GOOGLE_COVER = "https://books.google.com/books/content?id=g1AbCdEfGhI&printsec=frontcover&img=1";

describe("upsert_book", () => {
  it("re-uses a book matched by any identifier and fills its gaps", async () => {
    const first = await upsert(reader, ["Piranesi", ["Susanna Clarke"], null, null, 2020, null, null, "OL1W", null]);
    // Same work from Google Books, now with an ISBN and page count.
    const second = await upsert(other, ["Piranesi", ["Susanna Clarke"], null, GOOGLE_COVER, 2020, 272, "9780306406157", "OL1W", "g1AbCdEfGhI"]);
    expect(second).toBe(first);
    const third = await upsert(other, ["Piranesi (UK)", [], null, null, null, null, "9780306406157", null, null]);
    expect(third).toBe(first);

    const [book] = await db.admin("select title, page_count, isbn13, google_books_id, cover_url from public.books where id = $1", [first]);
    expect(book).toEqual({
      title: "Piranesi",
      page_count: 272,
      isbn13: "9780306406157",
      google_books_id: "g1AbCdEfGhI",
      cover_url: GOOGLE_COVER,
    });
  });

  it("keeps shared covers to the catalogs' own hosts and drops malformed ids", async () => {
    const id = await upsert(reader, ["Hosted Elsewhere", [], null, "https://attacker.test/p.png", null, null, "97803064X", "OLnope", "g!"]);
    const [book] = await db.admin("select cover_url, isbn13, open_library_id, google_books_id from public.books where id = $1", [id]);
    expect(book).toEqual({ cover_url: null, isbn13: null, open_library_id: null, google_books_id: null });
    for (const ok of [
      "https://covers.openlibrary.org/b/id/5-L.jpg",
      GOOGLE_COVER,
      "https://books.googleusercontent.com/x.jpg",
      "https://assets.hardcover.app/edition/1/a.jpg",
      "https://static.metron.cloud/media/issue/1.jpg",
    ]) {
      const kept = await upsert(reader, ["Hosted " + ok, [], null, ok, null, null, null, null, null]);
      const [row] = await db.admin("select cover_url from public.books where id = $1", [kept]);
      expect(row.cover_url).toBe(ok);
    }
  });

  it("keeps no page count that's really an audiobook's discs or a set's volumes, and lets a real one in later", async () => {
    const pages = async (id: string) => (await db.admin<{ page_count: number | null }>("select page_count from public.books where id = $1", [id]))[0].page_count;
    const id = await upsert(reader, ["The 7½ Deaths", ["Stuart Turton"], null, null, 2021, 1, null, "OL77W", null]);
    expect(await pages(id)).toBeNull();
    await upsert(other, ["The 7½ Deaths", ["Stuart Turton"], null, null, 2021, 480, null, "OL77W", null]);
    expect(await pages(id)).toBe(480);
    // A comic can be that short.
    await db.admin("update public.books set comic_kind = 'issue', page_count = 6 where id = $1", [id]);
    expect(await pages(id)).toBe(6);
  });

  it("only lets readers add books through upsert_book, never straight into the table", async () => {
    await expect(
      db.as(reader, (q) =>
        q("insert into public.books (title, cover_checked_at, details_checked_at) values ('Pre-checked', now(), now())"),
      ),
    ).rejects.toThrow(/permission denied/);
  });

  it("creates a new book when nothing matches, and refuses signed-out callers", async () => {
    const id = await upsert(reader, ["A Manual Entry", ["Me"], null, null, null, 120, null, null, null]);
    const again = await upsert(reader, ["A Manual Entry", ["Me"], null, null, null, 120, null, null, null]);
    // Same title, author and length: the same book, even without an identifier.
    expect(again).toBe(id);
    // No author to go by, so nothing safe to match on.
    const bare = ["No Author Given", [], null, null, null, 120, null, null, null];
    expect(await upsert(reader, bare)).not.toBe(await upsert(reader, bare));
    await expect(upsert(null, ["Nope", [], null, null, null, null, null, null, null])).rejects.toThrow();
  });
});

describe("progress logging", () => {
  it("moves the shelf along and keeps history", async () => {
    const bookId = await upsert(reader, ["Logging Test", [], null, null, null, 200, null, "OL2W", null]);
    const shelfId = await db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>(
        "insert into public.user_books (book_id, status, format, total_pages) values ($1, 'want_to_read', 'physical', 200) returning id",
        [bookId],
      );
      await q("insert into public.progress_events (user_book_id, format, percent, page) values ($1, 'physical', 25, 50)", [row.id]);
      return row.id;
    });
    let [shelf] = await db.admin("select status, progress_percent::float as p, started_on from public.user_books where id = $1", [shelfId]);
    expect(shelf).toMatchObject({ status: "reading", p: 25 });
    expect(shelf.started_on).not.toBeNull();

    await db.as(reader, (q) =>
      q("insert into public.progress_events (user_book_id, format, percent, page) values ($1, 'physical', 100, 200)", [shelfId]),
    );
    [shelf] = await db.admin("select status, finished_on from public.user_books where id = $1", [shelfId]);
    expect(shelf.status).toBe("finished");
    expect(shelf.finished_on).not.toBeNull();

    // Nobody else can log against your shelf.
    await expect(
      db.as(other, (q) =>
        q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 10)", [shelfId]),
      ),
    ).rejects.toThrow();
  });
});

describe("undoing progress", () => {
  it("falls back to the previous entry", async () => {
    const bookId = await upsert(reader, ["Undo Test", [], null, null, null, 100, null, "OL3W", null]);
    const shelfId = await db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>("insert into public.user_books (book_id) values ($1) returning id", [bookId]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 30)", [row.id]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 100)", [row.id]);
      return row.id;
    });
    await db.as(reader, (q) =>
      q("delete from public.progress_events where user_book_id = $1 and percent = 100", [shelfId]),
    );
    const [shelf] = await db.admin("select status, progress_percent::float as p, finished_on from public.user_books where id = $1", [shelfId]);
    expect(shelf).toEqual({ status: "reading", p: 30, finished_on: null });
  });
});

describe("book covers", () => {
  const ol = (id: number) => `https://covers.openlibrary.org/b/id/${id}-L.jpg`;

  it("refreshes the shared cover from the server only", async () => {
    const bookId = await upsert(reader, ["Cover Test", [], null, ol(1), null, null, null, null, null]);
    await db.as(reader, (q) => q("insert into public.user_books (book_id) values ($1)", [bookId]));
    const refresh = (url: string | null, olid: string | null = null) =>
      db.asServer(async (q) => {
        const [row] = await q<{ changed: boolean }>("select public.refresh_book_cover($1, $2, $3) as changed", [bookId, url, olid]);
        return row.changed;
      });

    // Readers can't call it, not even for a book on their own shelf.
    await expect(
      db.as(reader, (q) => q("select public.refresh_book_cover($1, $2)", [bookId, ol(2)])),
    ).rejects.toThrow(/permission denied/);
    await expect(refresh("https://evil.test/x.jpg")).rejects.toThrow(/catalog/);

    expect(await refresh(ol(2), "OL99W")).toBe(true);
    expect(await refresh(ol(2))).toBe(false);
    const [book] = await db.admin("select cover_url, open_library_id, cover_checked_at is not null as checked from public.books where id = $1", [bookId]);
    expect(book).toEqual({ cover_url: ol(2), open_library_id: "OL99W", checked: true });

    // A null pick keeps the cover and only marks it checked.
    expect(await refresh(null)).toBe(false);
    // Readers can't edit book rows directly.
    await expect(db.as(reader, (q) => q("update public.books set cover_url = $2 where id = $1", [bookId, ol(6)]))).rejects.toThrow();
  });

  it("saves a cover from Hardcover or Google Books when Open Library has none", async () => {
    for (const [i, url] of ["https://assets.hardcover.app/edition/1/a.jpg", GOOGLE_COVER].entries()) {
      const bookId = await upsert(reader, [`No Open Library Cover ${i}`, [], null, null, null, null, null, null, null]);
      await db.asServer((q) => q("select public.refresh_book_cover($1, $2)", [bookId, url]));
      expect(await db.admin("select cover_url from public.books where id = $1", [bookId])).toEqual([{ cover_url: url }]);
    }
  });

  it("hands books without a cover back to be looked up again", async () => {
    await db.admin(
      `insert into public.books (title, cover_url, cover_checked_at, created_at, comic_kind) values
         ('CU never checked', null, null, now(), null),
         ('CU new, checked yesterday', null, now() - interval '1 day', now() - interval '3 days', null),
         ('CU new, checked just now', null, now() - interval '1 hour', now() - interval '3 days', null),
         ('CU old, checked yesterday', null, now() - interval '1 day', now() - interval '90 days', null),
         ('CU old, checked last week', null, now() - interval '8 days', now() - interval '90 days', null),
         ('CU has a cover', '${ol(30)}', null, now(), null),
         ('CU opened from a suggestion, never checked', '${ol(31)}', null, now() - interval '2 hours', null),
         ('CU cover checked', '${ol(32)}', now() - interval '90 days', now() - interval '90 days', null),
         ('CU single issue', null, null, now(), 'issue')`,
    );
    await db.admin(
      `insert into public.books (title, merged_into) select 'CU joined to another', id from public.books where title = 'CU has a cover'`,
    );
    const batch = await db.asServer((q) => q<{ title: string }>("select title from public.cover_catch_up_batch(100)"));
    expect(batch.map((b) => b.title).filter((t) => t.startsWith("CU ")).sort()).toEqual([
      "CU never checked",
      "CU new, checked yesterday",
      "CU old, checked last week",
      "CU opened from a suggestion, never checked",
    ]);
    await expect(db.as(reader, (q) => q("select * from public.cover_catch_up_batch(10)"))).rejects.toThrow(/permission denied/);
  });

  it("keeps the covers picked for suggested books to the server", async () => {
    const add = (work: string, cover: string | null) =>
      db.asServer((q) => q("insert into public.work_covers (open_library_id, title, cover_url) values ($1, 'A Suggestion', $2)", [work, cover]));
    await add("OL991W", ol(40));
    await add("OL992W", null);
    await expect(add("OL993W", "https://x.test/c.jpg")).rejects.toThrow(/check constraint/);
    await expect(add("not a work", null)).rejects.toThrow(/check constraint/);
    await expect(db.as(reader, (q) => q("select * from public.work_covers"))).rejects.toThrow(/permission denied/);
    await expect(db.as(reader, (q) => q("insert into public.work_covers (open_library_id, title) values ('OL994W', 'Mine')"))).rejects.toThrow(/permission denied/);
  });

  it("lets readers choose cover art for their own copy only", async () => {
    const bookId = await upsert(reader, ["Own Cover Test", [], null, ol(10), null, null, null, null, null]);
    await db.as(reader, (q) => q("insert into public.user_books (book_id) values ($1)", [bookId]));
    const choose = (user: string, url: string | null) =>
      db.as(user, (q) => q("select public.set_my_book_cover($1, $2)", [bookId, url]));

    await choose(reader, ol(11));
    let [row] = await db.admin("select cover_url from public.user_books where user_id = $1 and book_id = $2", [reader, bookId]);
    expect(row.cover_url).toBe(ol(11));
    // The shared cover is untouched.
    const [book] = await db.admin("select cover_url from public.books where id = $1", [bookId]);
    expect(book.cover_url).toBe(ol(10));

    await expect(choose(other, ol(12))).rejects.toThrow(/shelf/);
    await expect(choose(reader, "https://x.test/c.jpg")).rejects.toThrow(/Open Library/);
    // Their own uploads are fine; someone else's are not.
    const upload = (user: string) => `https://abc.supabase.co/storage/v1/object/public/covers/${user}/${bookId}-1.jpg`;
    await choose(reader, upload(reader));
    await expect(choose(reader, upload(other))).rejects.toThrow(/Open Library/);
    // Nor straight into the table.
    await expect(
      db.as(reader, (q) => q("update public.user_books set cover_url = 'https://x.test/c.jpg' where book_id = $1", [bookId])),
    ).rejects.toThrow();

    await choose(reader, null);
    [row] = await db.admin("select cover_url from public.user_books where user_id = $1 and book_id = $2", [reader, bookId]);
    expect(row.cover_url).toBeNull();
  });
});

describe("titles in the reader's language", () => {
  it("renames a book once, on its first check only", async () => {
    const bookId = await upsert(reader, ["Пикник на обочине", ["Arkady Strugatsky"], null, null, null, null, null, null, null]);
    await db.as(reader, (q) => q("insert into public.user_books (book_id) values ($1)", [bookId]));
    const refresh = (title: string) =>
      db.asServer((q) => q("select public.refresh_book_cover($1, null, null, $2)", [bookId, title]));
    await refresh("Roadside Picnic");
    await refresh("Something Else");
    const [book] = await db.admin("select title from public.books where id = $1", [bookId]);
    expect(book.title).toBe("Roadside Picnic");
  });
});

describe("club cover art", () => {
  const ol = (id: number) => `https://covers.openlibrary.org/b/id/${id}-L.jpg`;

  it("follows the owner's art until an admin picks one", async () => {
    const owner = await db.createUser("cover-owner@example.com");
    const member = await db.createUser("cover-member@example.com");
    const clubId = await db.as(owner, async (q) => {
      const [row] = await q<{ id: string }>("select public.create_club('Cover Club') as id");
      return row.id;
    });
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [clubId, member]);
    const bookId = await upsert(owner, ["Club Cover Book", [], null, ol(20), null, null, null, null, null]);
    await db.as(owner, (q) => q("insert into public.user_books (book_id) values ($1)", [bookId]));
    await db.as(owner, (q) => q("select public.set_my_book_cover($1, $2)", [bookId, ol(21)]));

    const clubBookId = await db.as(owner, async (q) => {
      const [row] = await q<{ id: string }>("insert into public.club_books (club_id, book_id) values ($1, $2) returning id", [clubId, bookId]);
      return row.id;
    });
    const cover = async () => (await db.admin("select cover_url, cover_chosen from public.club_books where id = $1", [clubBookId]))[0];
    expect(await cover()).toEqual({ cover_url: ol(21), cover_chosen: false });

    // The owner changes their art: the club follows.
    await db.as(owner, (q) => q("select public.set_my_book_cover($1, $2)", [bookId, ol(22)]));
    expect((await cover()).cover_url).toBe(ol(22));

    // Members can't choose; admins can, and it sticks.
    await expect(db.as(member, (q) => q("select public.set_club_book_cover($1, $2)", [clubBookId, ol(23)]))).rejects.toThrow(/admins/);
    await db.as(owner, (q) => q("select public.set_club_book_cover($1, $2)", [clubBookId, ol(23)]));
    await db.as(owner, (q) => q("select public.set_my_book_cover($1, $2)", [bookId, ol(24)]));
    expect(await cover()).toEqual({ cover_url: ol(23), cover_chosen: true });

    // Reset: back to the owner's art.
    await db.as(owner, (q) => q("select public.set_club_book_cover($1, null)", [clubBookId]));
    expect(await cover()).toEqual({ cover_url: ol(24), cover_chosen: false });

    // The owner's own photo stays theirs: the club shows the book's cover instead.
    const photo = `https://abc.supabase.co/storage/v1/object/public/covers/${owner}/${bookId}-2.jpg`;
    await db.as(owner, (q) => q("select public.set_my_book_cover($1, $2)", [bookId, photo]));
    expect(await cover()).toEqual({ cover_url: null, cover_chosen: false });
    await expect(db.as(owner, (q) => q("select public.set_club_book_cover($1, $2)", [clubBookId, photo]))).rejects.toThrow(/Open Library/);
  });
});
