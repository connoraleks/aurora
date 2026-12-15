import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let cat: string; // member who never brings a list
let outsider: string;
let clubId: string;

interface Overlap {
  match_key: string;
  book_id: string;
  title: string;
  wanted_by: string[];
  wanted_count: number;
  in_club: boolean;
  nominated: boolean;
}

async function book(title: string, authors: string[], openLibraryId: string | null = null, isbn: string | null = null) {
  const [row] = await db.admin<{ id: string }>(
    "insert into public.books (title, authors, open_library_id, isbn13) values ($1, $2, $3, $4) returning id",
    [title, authors, openLibraryId, isbn],
  );
  return row.id;
}

async function want(user: string, bookId: string, status = "want_to_read") {
  const [row] = await db.as(user, (q) =>
    q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, $2) returning id", [bookId, status]),
  );
  return row.id;
}

const overlap = (user: string) =>
  db.as(user, (q) => q<Overlap>("select * from public.club_wishlist_overlap($1)", [clubId]));

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("wl-owner@example.com");
  ana = await db.createUser("wl-ana@example.com");
  ben = await db.createUser("wl-ben@example.com");
  cat = await db.createUser("wl-cat@example.com");
  outsider = await db.createUser("wl-out@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Wishers') as id"))[0].id);
  const [{ code }] = await db.as(owner, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
  );
  for (const u of [ana, ben, cat]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
  // Private shelves: the opt-in must still work.
  for (const u of [ana, ben]) {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [u]);
  }
});

afterAll(async () => {
  await db?.close();
});

describe("club wishlists", () => {
  it("only lets members bring their own list, from their own shelves", async () => {
    await expect(db.as(outsider, (q) => q("insert into public.club_wishlists (club_id) values ($1)", [clubId]))).rejects.toThrow();
    const [{ id: benShelf }] = await db.as(ben, (q) =>
      q<{ id: string }>("insert into public.collections (name) values ('Club picks') returning id"),
    );
    await expect(
      db.as(ana, (q) => q("insert into public.club_wishlists (club_id, collection_id) values ($1, $2)", [clubId, benShelf])),
    ).rejects.toThrow();
    await db.as(ana, (q) => q("insert into public.club_wishlists (club_id) values ($1)", [clubId]));
    await db.as(ben, (q) => q("insert into public.club_wishlists (club_id, collection_id) values ($1, $2)", [clubId, benShelf]));
    expect(await db.as(cat, (q) => q("select user_id from public.club_wishlists where club_id = $1", [clubId]))).toHaveLength(2);
    expect(await db.as(outsider, (q) => q("select user_id from public.club_wishlists where club_id = $1", [clubId]))).toHaveLength(0);
  });

  it("finds books on two lists, matching editions, and never shows single wants", async () => {
    const [{ id: benShelf }] = await db.admin<{ id: string }>("select id from public.collections where user_id = $1", [ben]);
    const shelve = async (user: string, bookId: string, status?: string) => {
      const entry = await want(user, bookId, status);
      if (user === ben) {
        await db.as(ben, (q) => q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [benShelf, entry]));
      }
    };
    // Same work, two editions with different ids and a subtitle.
    const wind1 = await book("The Name of the Wind", ["Patrick Rothfuss"], "OL8479867W");
    const wind2 = await book("The Name of the Wind: Kingkiller Chronicle", ["Rothfuss, Patrick"], null, "9780756404741");
    // Same book row (same ISBN / work id is one row).
    const stone = await book("Harry Potter and the Philosopher's Stone", ["J. K. Rowling"], "OL82563W");
    const lonely = await book("Only Ana Wants This", ["Someone"]);
    const finished = await book("Already Read", ["Writer"]);

    await shelve(ana, wind1);
    await shelve(ben, wind2);
    await shelve(ana, stone);
    await shelve(ben, stone);
    await shelve(ana, lonely);
    await shelve(ana, finished);
    await shelve(ben, finished, "finished"); // finished books on a shelf don't count
    // Cat wants Wind too but hasn't brought a list.
    await want(cat, wind1);

    const rows = await overlap(cat);
    const titles = rows.map((r) => r.title).sort();
    expect(titles).toEqual(["Harry Potter and the Philosopher's Stone", "The Name of the Wind"]);
    const wind = rows.find((r) => r.title === "The Name of the Wind")!;
    expect(wind.wanted_count).toBe(2);
    expect(wind.wanted_by.sort()).toEqual([ana, ben].sort());
    expect(rows.some((r) => r.title === "Only Ana Wants This")).toBe(false);
    expect(await overlap(outsider)).toHaveLength(0);
  });

  it("never counts you toward what you're shown, so wanting everything reveals nothing", async () => {
    // Ana and Ben both want the Stone: Cat sees it, but Ana (one other person) doesn't.
    expect((await overlap(cat)).some((r) => r.title === "Harry Potter and the Philosopher's Stone")).toBe(true);
    expect((await overlap(ana)).some((r) => r.title === "Harry Potter and the Philosopher's Stone")).toBe(false);
    expect((await overlap(ben)).some((r) => r.title === "Harry Potter and the Philosopher's Stone")).toBe(false);
  });

  it("ranks by how many want it and stops counting people who leave or block", async () => {
    await db.as(cat, (q) => q("insert into public.club_wishlists (club_id) values ($1)", [clubId]));
    let rows = await overlap(owner);
    expect(rows[0].title).toBe("The Name of the Wind");
    expect(rows[0].wanted_count).toBe(3);

    await db.as(ana, (q) => q("insert into public.blocks (blocked_id) values ($1)", [cat]));
    rows = await overlap(ben);
    expect(rows.find((r) => r.title === "The Name of the Wind")!.wanted_count).toBe(3);
    // Ana only sees books two other people want, and with Cat blocked that's just Ben.
    rows = await overlap(ana);
    expect(rows.find((r) => r.title === "The Name of the Wind")).toBeUndefined();
    await db.as(ana, (q) => q("delete from public.blocks where blocked_id = $1", [cat]));

    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, cat]);
    rows = await overlap(owner);
    expect(rows.find((r) => r.title === "The Name of the Wind")!.wanted_count).toBe(2);
  });

  it("lets admins put the top overlaps up for a vote without using their nominations", async () => {
    await expect(db.as(ana, (q) => q("select public.nominate_wishlist_overlaps($1, 5)", [clubId]))).rejects.toThrow();
    const [{ round }] = await db.as(owner, (q) =>
      q<{ round: string }>("select public.nominate_wishlist_overlaps($1, 5) as round", [clubId]),
    );
    const noms = await db.admin<{ pitch: string; from_overlap: boolean; nominated_by: string }>(
      "select pitch, from_overlap, nominated_by from public.round_nominations where round_id = $1",
      [round],
    );
    expect(noms).toHaveLength(2);
    expect(noms.every((n) => n.from_overlap && n.nominated_by === owner)).toBe(true);
    expect(noms.map((n) => n.pitch)).toContain("On 2 wishlists");

    // Owner still has their own two nominations.
    const extra = await book("Owner Pick", ["Someone Else"]);
    await db.as(owner, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [round, extra]));

    // Already nominated, so nothing new to add.
    await expect(db.as(owner, (q) => q("select public.nominate_wishlist_overlaps($1, 5)", [clubId]))).rejects.toThrow(/no overlaps/);
    const rows = await overlap(owner);
    expect(rows.every((r) => r.nominated)).toBe(true);

    // A member can't fake an overlap nomination to dodge the limit.
    const [b1, b2, b3] = [await book("M1", ["A"]), await book("M2", ["B"]), await book("M3", ["C"])];
    await db.as(ben, (q) => q("insert into public.round_nominations (round_id, book_id, from_overlap) values ($1, $2, true)", [round, b1]));
    await db.as(ben, (q) => q("insert into public.round_nominations (round_id, book_id, from_overlap) values ($1, $2, true)", [round, b2]));
    await expect(
      db.as(ben, (q) => q("insert into public.round_nominations (round_id, book_id, from_overlap) values ($1, $2, true)", [round, b3])),
    ).rejects.toThrow(/all your nominations/);
  });

  it("drops the share when the shelf it points at is deleted", async () => {
    await db.as(ben, (q) => q("delete from public.collections where user_id = $1", [ben]));
    expect(await db.admin("select 1 from public.club_wishlists where user_id = $1", [ben])).toHaveLength(0);
  });
});
