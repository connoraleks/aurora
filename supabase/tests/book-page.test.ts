import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let me: string;
let friend: string;
let privateFriend: string;
let clubmate: string;
let stranger: string;
let blocked: string;

async function book(title: string, authors: string[], openLibraryId: string | null = null) {
  const [row] = await db.admin<{ id: string }>(
    "insert into public.books (title, authors, open_library_id) values ($1, $2, $3) returning id",
    [title, authors, openLibraryId],
  );
  return row.id;
}

async function shelve(user: string, bookId: string, status: string, percent = 0, rating: number | null = null) {
  await db.as(user, (q) =>
    q("insert into public.user_books (book_id, status, progress_percent, rating) values ($1, $2, $3, $4)", [
      bookId,
      status,
      percent,
      rating,
    ]),
  );
}

interface Person {
  user_id: string;
  username: string;
  status: string;
  progress_percent: string;
  rating: number | null;
  is_friend: boolean;
}

const people = (user: string, bookId: string) =>
  db.as(user, (q) => q<Person>("select * from public.book_people($1)", [bookId]));

beforeAll(async () => {
  db = await createTestDb();
  me = await db.createUser("bp-me@example.com");
  friend = await db.createUser("bp-friend@example.com");
  privateFriend = await db.createUser("bp-private@example.com");
  clubmate = await db.createUser("bp-clubmate@example.com");
  stranger = await db.createUser("bp-stranger@example.com");
  blocked = await db.createUser("bp-blocked@example.com");
  for (const other of [friend, privateFriend, blocked]) {
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [
      me,
      other,
    ]);
  }
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [
    privateFriend,
  ]);
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone')", [stranger]);
  await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [me, blocked]);
  const clubId = await db.as(
    me,
    async (q) => (await q<{ id: string }>("select public.create_club('Page Turners') as id"))[0].id,
  );
  const [{ code }] = await db.as(me, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
  );
  await db.as(clubmate, (q) => q("select public.redeem_club_invite($1)", [code]));
});

afterAll(async () => {
  await db?.close();
});

describe("set_book_details", () => {
  it("saves a description once, with its source", async () => {
    const b = await book("Described", ["A Writer"]);
    await db.asServer((q) => q("select public.set_book_details($1, $2, $3)", [b, "  A fine book about things.  ", "open_library"]));
    let [row] = await db.admin<{ description: string; description_source: string; details_checked_at: string | null }>(
      "select description, description_source, details_checked_at from public.books where id = $1",
      [b],
    );
    expect(row.description).toBe("A fine book about things.");
    expect(row.description_source).toBe("open_library");
    expect(row.details_checked_at).not.toBeNull();
    await db.asServer((q) => q("select public.set_book_details($1, $2, $3)", [b, "Vandalism.", "google_books"]));
    [row] = await db.admin("select description, description_source, details_checked_at from public.books where id = $1", [b]);
    expect(row.description).toBe("A fine book about things.");
    expect(row.description_source).toBe("open_library");
  });

  it("remembers that nothing was found, keeps an existing description and ignores unknown sources", async () => {
    const empty = await book("Undescribed", ["B Writer"]);
    await db.asServer((q) => q("select public.set_book_details($1, $2, $3)", [empty, null, null]));
    const [row] = await db.admin<{ description: string | null; details_checked_at: string | null }>(
      "select description, details_checked_at from public.books where id = $1",
      [empty],
    );
    expect(row.description).toBeNull();
    expect(row.details_checked_at).not.toBeNull();

    const [kept] = await db.admin<{ id: string }>(
      "insert into public.books (title, authors, description) values ('Imported', '{C Writer}', 'From an import.') returning id",
    );
    await db.asServer((q) => q("select public.set_book_details($1, $2, $3)", [kept.id, "Something else.", "google_books"]));
    const [k] = await db.admin<{ description: string; description_source: string | null }>(
      "select description, description_source from public.books where id = $1",
      [kept.id],
    );
    expect(k).toEqual({ description: "From an import.", description_source: null });

    const odd = await book("Odd Source", ["D Writer"]);
    await db.asServer((q) => q("select public.set_book_details($1, $2, $3)", [odd, "A real description here.", "somewhere"]));
    const [o] = await db.admin<{ description: string; description_source: string | null }>(
      "select description, description_source from public.books where id = $1",
      [odd],
    );
    expect(o).toEqual({ description: "A real description here.", description_source: null });
  });

  it("is for the server only: a reader can't write a book's description", async () => {
    const b = await book("Not Yours To Describe", ["E Writer"]);
    const write = (user: string | null) =>
      db.as(user, (q) => q("select public.set_book_details($1, $2, $3)", [b, "Vandalism.", "open_library"]));
    await expect(write(me)).rejects.toThrow();
    await expect(write(null)).rejects.toThrow();
    const [row] = await db.admin<{ description: string | null; details_checked_at: string | null }>(
      "select description, details_checked_at from public.books where id = $1",
      [b],
    );
    expect(row).toEqual({ description: null, details_checked_at: null });
  });
});

describe("replace_book_description", () => {
  const french = "Catabase, nom féminin, du grec ancien.";
  const replace = (b: string, was: string, text: string | null, source: string | null) =>
    db.asServer((q) => q("select public.replace_book_description($1, $2, $3, $4)", [b, was, text, source]));
  const saved = async (b: string) =>
    (await db.admin<{ description: string | null; description_source: string | null }>("select description, description_source from public.books where id = $1", [b]))[0];
  const described = async (title: string) => {
    const b = await book(title, ["F Writer"]);
    await db.asServer((q) => q("select public.set_book_details($1, $2, $3)", [b, french, "open_library"]));
    return b;
  };

  it("replaces the text it was shown, or takes it away", async () => {
    const b = await described("Katabasis");
    await replace(b, french, " Alice Law descends to Hell. ", "google_books");
    expect(await saved(b)).toEqual({ description: "Alice Law descends to Hell.", description_source: "google_books" });
    await replace(b, french, "Too late.", "open_library");
    expect(await saved(b)).toEqual({ description: "Alice Law descends to Hell.", description_source: "google_books" });
    await replace(b, "Alice Law descends to Hell.", null, null);
    expect(await saved(b)).toEqual({ description: null, description_source: null });
  });

  it("leaves a description that isn't from a catalog, and unknown sources", async () => {
    const [own] = await db.admin<{ id: string }>("insert into public.books (title, authors, description) values ('Imported too', '{G Writer}', $1) returning id", [french]);
    await replace(own.id, french, "Something else.", "google_books");
    expect(await saved(own.id)).toEqual({ description: french, description_source: null });
    const b = await described("Odd Replacement");
    await replace(b, french, "Something else.", "somewhere");
    expect(await saved(b)).toEqual({ description: french, description_source: "open_library" });
  });

  it("is for the server only", async () => {
    const b = await described("Not Yours To Replace");
    for (const user of [me, null])
      await expect(db.as(user, (q) => q("select public.replace_book_description($1, $2, $3, $4)", [b, french, "Vandalism.", "open_library"]))).rejects.toThrow();
    expect((await saved(b)).description).toBe(french);
  });
});

describe("book_people", () => {
  it("lists friends and clubmates with the book, never private shelves, strangers, blocked people or me", async () => {
    const b = await book("The Shared Book", ["E Writer"], "OL2000001W");
    await shelve(me, b, "reading", 42);
    await shelve(friend, b, "finished", 100, 9);
    await shelve(clubmate, b, "reading", 62);
    await shelve(privateFriend, b, "reading", 10);
    await shelve(stranger, b, "want_to_read");
    await shelve(blocked, b, "reading", 5);
    const rows = await people(me, b);
    const byUser = new Map(rows.map((r) => [r.user_id, r]));
    expect([...byUser.keys()].sort()).toEqual([friend, clubmate].sort());
    expect(byUser.get(friend)).toMatchObject({ status: "finished", rating: 9, is_friend: true });
    expect(Number(byUser.get(friend)!.progress_percent)).toBe(100);
    expect(byUser.get(clubmate)).toMatchObject({ status: "reading", is_friend: false });
    expect(Number(byUser.get(clubmate)!.progress_percent)).toBe(62);
  });

  it("counts another catalog copy of the same work, one row per person", async () => {
    const mine = await book("Two Copies", ["F Writer"], null);
    const theirs = await book("Two Copies", ["F Writer"], null);
    await shelve(friend, theirs, "reading", 30);
    await shelve(friend, mine, "want_to_read");
    const rows = await people(me, mine);
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ user_id: friend, status: "reading" });
  });

  it("shows nothing to a stranger", async () => {
    const b = await book("Nobody's Business", ["G Writer"]);
    await shelve(friend, b, "reading", 20);
    expect(await people(stranger, b)).toEqual([]);
  });
});
