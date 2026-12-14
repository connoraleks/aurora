import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let ann: string; // saves the quotes
let bea: string; // friend, reading at 30%
let cal: string; // friend, hasn't started the book
let dan: string; // stranger
let eve: string; // friend, finished
let fay: string; // friend, on her list with the spoiler shield off
let gus: string; // clubmate only: the club is reading the book now, he has no shelf row
let hal: string; // friend ann has blocked
let operator: string;

let bookId: string; // Piranesi
let otherEdition: string; // the same work, another catalog row
let otherBook: string;

let early: string; // 10%
let late: string; // 60%
let secret: string; // Only me, no place
let elsewhere: string; // 40%, saved against the other edition

interface QuoteRow {
  id: string;
  user_id: string;
  body: string;
  percent: number | null;
  mine: boolean;
  covered: boolean;
  pinned: boolean;
  book_id: string;
}
interface BookQuotes {
  viewer: "reading" | "not_started";
  quotes: QuoteRow[];
  locked_count: number;
  next_locked_percent: number | null;
}
interface ReaderQuotes {
  quotes: (QuoteRow & { book_title: string })[];
  total: number;
  locked_count: number;
}

async function expectDenied(p: Promise<unknown>) {
  await expect(p).rejects.toThrow();
}

const visibleIds = (viewer: string) =>
  db.as(viewer, async (q) => (await q<{ id: string }>("select id from public.quotes where user_id = $1", [ann])).map((r) => r.id));
const bookQuotes = (viewer: string, book = bookId) =>
  db.as(viewer, async (q) => (await q<{ r: BookQuotes }>("select public.book_quotes($1) as r", [book]))[0].r);
const readerQuotes = (viewer: string, who = ann) =>
  db.as(viewer, async (q) => (await q<{ r: ReaderQuotes }>("select public.reader_quotes($1) as r", [who]))[0].r);
const save = (user: string, book: string, body: string, percent: number | null, extra = "") =>
  db.as(user, async (q) =>
    (
      await q<{ id: string }>(
        `insert into public.quotes (book_id, body, percent${extra ? ", visibility" : ""}) values ($1, $2, $3${extra ? `, '${extra}'` : ""}) returning id`,
        [book, body, percent],
      )
    )[0].id,
  );

beforeAll(async () => {
  db = await createTestDb();
  ann = await db.createUser("q-ann@example.com", { full_name: "Ann Author" });
  bea = await db.createUser("q-bea@example.com");
  cal = await db.createUser("q-cal@example.com");
  dan = await db.createUser("q-dan@example.com");
  eve = await db.createUser("q-eve@example.com");
  fay = await db.createUser("q-fay@example.com");
  gus = await db.createUser("q-gus@example.com");
  hal = await db.createUser("q-hal@example.com");
  operator = await db.createUser("q-op@example.com");
  await db.admin("insert into app.operators (user_id) values ($1)", [operator]);

  for (const friend of [bea, cal, eve, fay, hal]) {
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [ann, friend]);
  }
  await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [ann, hal]);

  [bookId, otherEdition, otherBook] = await db.as(ann, async (q) => {
    const a = await q<{ id: string }>(
      "insert into public.books (title, authors) values ('Piranesi', '{Susanna Clarke}') returning id",
    );
    const b = await q<{ id: string }>(
      // Same book to app.book_match_key: the subtitle is dropped, the author's surname matches.
      "insert into public.books (title, authors, isbn13) values ('Piranesi: A Novel', '{Clarke, Susanna}', '9781635575637') returning id",
    );
    const c = await q<{ id: string }>("insert into public.books (title, authors) values ('Circe', '{Madeline Miller}') returning id");
    return [a[0].id, b[0].id, c[0].id];
  });

  // A club of ann and gus, reading the book now.
  const clubId = await db.as(ann, async (q) => (await q<{ id: string }>("select public.create_club('Quoters', null) as id"))[0].id);
  const code = await db.as(ann, async (q) => (await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]))[0].code);
  await db.as(gus, (q) => q("select public.redeem_club_invite($1)", [code]));
  await db.as(ann, (q) => q("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current')", [clubId, bookId]));

  const shelve = (user: string, status: string, percent: number, shield = true) =>
    db.as(user, (q) =>
      q("insert into public.user_books (book_id, status, progress_percent, spoiler_shield) values ($1, $2, $3, $4)", [bookId, status, percent, shield]),
    );
  await shelve(ann, "reading", 80);
  await shelve(bea, "reading", 30);
  await shelve(eve, "finished", 100);
  await shelve(fay, "want_to_read", 0, false);

  early = await save(ann, bookId, "The Beauty of the House is immeasurable; its Kindness infinite.", 10);
  late = await save(ann, bookId, "A quote from late in the book.", 60);
  secret = await save(ann, bookId, "Only for me.", null, "private");
  elsewhere = await save(ann, otherEdition, "Saved against the other edition.", 40);
});

afterAll(async () => {
  await db?.close();
});

describe("saving quotes", () => {
  it("needs a place before a quote can be shared, but not for Only me", async () => {
    await expectDenied(save(ann, otherBook, "No place, shared.", null));
    const id = await save(ann, otherBook, "No place, private.", null, "private");
    await expectDenied(db.as(ann, (q) => q("update public.quotes set visibility = 'shelf' where id = $1", [id])));
    await db.as(ann, (q) => q("update public.quotes set visibility = 'shelf', percent = 12 where id = $1", [id]));
    await db.as(ann, (q) => q("delete from public.quotes where id = $1", [id]));
  });

  it("keeps passages short and tidy", async () => {
    await expectDenied(save(ann, otherBook, "x".repeat(1001), 5));
    await expectDenied(save(ann, otherBook, "  padded  ", 5));
    await expectDenied(save(ann, otherBook, "", 5));
    await expectDenied(save(ann, otherBook, "Fine.", 101));
  });

  it("only lets you write your own", async () => {
    await expectDenied(db.as(bea, (q) => q("insert into public.quotes (user_id, book_id, body, percent) values ($1, $2, 'Forged', 5)", [ann, bookId])));
    await db.as(bea, (q) => q("update public.quotes set body = 'Hacked' where id = $1", [early]));
    await db.as(bea, (q) => q("delete from public.quotes where id = $1", [early]));
    const [row] = await db.admin<{ body: string }>("select body from public.quotes where id = $1", [early]);
    expect(row.body).toMatch(/^The Beauty/);
    await expectDenied(db.as(ann, (q) => q("update public.quotes set book_id = $2 where id = $1", [early, otherBook])));
  });

  it("stops at 100 quotes a book", async () => {
    await db.as(cal, (q) =>
      q("insert into public.quotes (book_id, body, percent) select $1, 'Line ' || n, 1 from generate_series(1, 100) n", [otherBook]),
    );
    await expectDenied(save(cal, otherBook, "One too many.", 1));
    await db.admin("delete from public.quotes where user_id = $1", [cal]);
  });
});

describe("who sees a quote", () => {
  it("always shows you your own, private ones included", async () => {
    expect((await visibleIds(ann)).sort()).toEqual([early, late, secret, elsewhere].sort());
  });

  it("locks quotes further on than a reader has got, in any edition", async () => {
    // bea is 30% in: the 40% quote was saved against another edition of the same book.
    expect(await visibleIds(bea)).toEqual([early]);
    await db.as(bea, (q) => q("update public.user_books set progress_percent = 45 where book_id = $1", [bookId]));
    expect((await visibleIds(bea)).sort()).toEqual([early, elsewhere].sort());
    await db.as(bea, (q) => q("update public.user_books set progress_percent = 30 where book_id = $1", [bookId]));
  });

  it("shows everything to someone who finished or turned the shield off", async () => {
    expect((await visibleIds(eve)).sort()).toEqual([early, late, elsewhere].sort());
    expect((await visibleIds(fay)).sort()).toEqual([early, late, elsewhere].sort());
  });

  it("shows everything to someone who hasn't started (the apps cover it)", async () => {
    expect((await visibleIds(cal)).sort()).toEqual([early, late, elsewhere].sort());
  });

  it("treats a club's current book as being read from the first page", async () => {
    expect(await visibleIds(gus)).toEqual([]);
  });

  it("never shows Only me quotes, strangers anything, or anything across a block", async () => {
    for (const viewer of [bea, cal, eve, fay, gus]) expect(await visibleIds(viewer)).not.toContain(secret);
    expect(await visibleIds(dan)).toEqual([]);
    expect(await visibleIds(hal)).toEqual([]);
    await expectDenied(db.as(null, (q) => q("select * from public.quotes")));
  });

  it("follows the reader's shelf privacy", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone')", [ann]);
    expect((await visibleIds(dan)).sort()).toEqual([early, late, elsewhere].sort());
    await db.admin("update public.user_settings set shelf_visibility = 'only_me' where user_id = $1", [ann]);
    expect(await visibleIds(cal)).toEqual([]);
    await db.admin("delete from public.user_settings where user_id = $1", [ann]);
  });
});

describe("book_quotes", () => {
  it("lists your own first, in book order, across editions", async () => {
    const r = await bookQuotes(ann);
    expect(r.viewer).toBe("reading");
    expect(r.quotes.map((q) => q.id)).toEqual([early, elsewhere, late, secret]);
    expect(r.quotes.every((q) => q.mine && !q.covered)).toBe(true);
    expect(r.locked_count).toBe(0);
  });

  it("counts what is locked for a reader without sending it", async () => {
    const r = await bookQuotes(bea);
    expect(r.viewer).toBe("reading");
    expect(r.quotes.map((q) => q.id)).toEqual([early]);
    expect(r.quotes[0].covered).toBe(false);
    expect(r.locked_count).toBe(2);
    expect(Number(r.next_locked_percent)).toBe(40);
    expect(JSON.stringify(r)).not.toContain("late in the book");
  });

  it("covers quotes for someone who hasn't started", async () => {
    const r = await bookQuotes(cal);
    expect(r.viewer).toBe("not_started");
    expect(r.quotes.map((q) => q.id)).toEqual([early, elsewhere, late]);
    expect(r.quotes.every((q) => q.covered && !q.mine)).toBe(true);
    expect(r.locked_count).toBe(0);
  });

  it("locks everything for a clubmate whose club is reading it now", async () => {
    const r = await bookQuotes(gus);
    expect(r.viewer).toBe("reading");
    expect(r.quotes).toEqual([]);
    expect(r.locked_count).toBe(3);
  });

  it("is for friends and clubmates, not strangers with public shelves", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone')", [ann]);
    const r = await bookQuotes(dan);
    expect(r.quotes).toEqual([]);
    expect(r.locked_count).toBe(0);
    await db.admin("delete from public.user_settings where user_id = $1", [ann]);
  });

  it("finds the book from either edition", async () => {
    const r = await bookQuotes(eve, otherEdition);
    expect(r.quotes.map((q) => q.id)).toEqual([early, elsewhere, late]);
    expect(r.quotes.every((q) => !q.covered)).toBe(true);
  });
});

describe("reader_quotes", () => {
  it("puts pinned favourites first and allows three", async () => {
    const extra: string[] = [];
    for (const n of [1, 2, 3]) extra.push(await save(ann, otherBook, `Circe line ${n}`, n));
    await db.as(ann, (q) => q("update public.quotes set pinned_at = now() where id = any($1)", [[late, extra[0], extra[1]]]));
    await expectDenied(db.as(ann, (q) => q("update public.quotes set pinned_at = now() where id = $1", [early])));

    const mine = await readerQuotes(ann);
    expect(mine.total).toBe(7);
    expect(mine.quotes.slice(0, 3).every((q) => q.pinned)).toBe(true);
    expect(mine.quotes.slice(3).some((q) => q.pinned)).toBe(false);
    expect(mine.quotes.find((q) => q.id === extra[0])?.book_title).toBe("Circe");

    // Only me unpins.
    await db.as(ann, (q) => q("update public.quotes set visibility = 'private' where id = $1", [extra[0]]));
    expect((await readerQuotes(ann)).quotes.filter((q) => q.pinned)).toHaveLength(2);
    await db.as(ann, (q) => q("update public.quotes set pinned_at = now() where id = $1", [early]));
    await db.as(ann, (q) => q("update public.quotes set pinned_at = null where id = any($1)", [[early, late, extra[1]]]));
    await db.admin("delete from public.quotes where id = any($1)", [extra]);
  });

  it("covers per book and counts what is locked", async () => {
    const circe = await save(ann, otherBook, "A Circe quote.", 50);
    const r = await readerQuotes(bea);
    expect(r.quotes.map((q) => q.id).sort()).toEqual([early, circe].sort());
    expect(r.quotes.find((q) => q.id === early)?.covered).toBe(false);
    expect(r.quotes.find((q) => q.id === circe)?.covered).toBe(true);
    expect(r.locked_count).toBe(2);
    expect(r.total).toBe(2);

    expect((await readerQuotes(dan)).quotes).toEqual([]);
    expect((await readerQuotes(hal)).quotes).toEqual([]);
    await db.admin("delete from public.quotes where id = $1", [circe]);
  });
});

describe("reporting a quote", () => {
  it("goes to the operators, who can take it down", async () => {
    await expectDenied(db.as(dan, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('quote', $1, 'spam')", [early])));
    await expectDenied(db.as(cal, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('quote', $1, 'spam')", [secret])));
    const report = await db.as(cal, async (q) =>
      (await q<{ id: string }>("insert into public.reports (subject_type, subject_id, reason) values ('quote', $1, 'harassment') returning id", [late]))[0].id,
    );

    const inbox = await db.as(operator, (q) =>
      q<{ id: string; subject_type: string; content: string; target_user_id: string; content_gone: boolean }>("select * from public.operator_reports()"),
    );
    const row = inbox.find((r) => r.id === report)!;
    expect(row.subject_type).toBe("quote");
    expect(row.content).toContain("late in the book");
    expect(row.target_user_id).toBe(ann);
    expect(row.content_gone).toBe(false);

    await db.as(operator, (q) => q("select public.operator_resolve_report($1, 'remove')", [report]));
    expect(await db.admin("select 1 from public.quotes where id = $1", [late])).toHaveLength(0);
    const [after] = await db.admin<{ status: string }>("select status from public.reports where id = $1", [report]);
    expect(after.status).toBe("actioned");
  });
});
