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

const everyWish = (user: string, club = clubId) =>
  db.as(user, (q) => q<Overlap>("select * from public.club_wishlist_books($1)", [club]));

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
    // Nor does the page's list of what the others want, while their shelves are hidden.
    expect((await everyWish(cat)).map((r) => r.title).sort()).toEqual((await overlap(cat)).map((r) => r.title).sort());
    expect(await everyWish(ana)).toEqual([]);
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

/** Connor's club: three members, three lists, shelves clubmates may see, one book on two of them. */
describe("a small club whose shelves are open", () => {
  let dana: string;
  let eli: string;
  let fay: string; // shows their shelf to nobody
  let club: string;
  let shared: string;
  let single: string;
  let elisShelf: string;

  const titles = async (user: string) => (await everyWish(user, club)).map((r) => r.title).sort();
  const overlaps = (user: string) =>
    db.as(user, async (q) => (await q<Overlap>("select * from public.club_wishlist_overlap($1)", [club])).map((r) => r.title));

  beforeAll(async () => {
    dana = await db.createUser("wl-dana@example.com");
    eli = await db.createUser("wl-eli@example.com");
    fay = await db.createUser("wl-fay@example.com");
    club = await db.as(dana, async (q) => (await q<{ id: string }>("select public.create_club('Small club') as id"))[0].id);
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member'), ($1, $3, 'member')", [club, eli, fay]);
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [fay]);
    shared = await book("Wanted By Two", ["Writer One"]);
    single = await book("Wanted By Eli", ["Writer Two"]);
    const secret = await book("Eli's Private Wish", ["Writer Three"]);
    const hidden = await book("Wanted By Fay", ["Writer Four"]);
    elisShelf = await db.as(eli, async (q) => (await q<{ id: string }>("insert into public.collections (name) values ('For the club') returning id"))[0].id);
    for (const b of [shared, single, secret]) {
      const copy = await want(eli, b);
      await db.as(eli, (q) => q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [elisShelf, copy]));
    }
    await db.as(eli, (q) => q("update public.user_books set private = true where book_id = $1", [secret]));
    await want(dana, shared);
    await want(dana, await book("Wanted By Dana", ["Writer Five"]));
    await want(fay, hidden);
    await db.as(dana, (q) => q("insert into public.club_wishlists (club_id) values ($1)", [club]));
    await db.as(eli, (q) => q("insert into public.club_wishlists (club_id, collection_id) values ($1, $2)", [club, elisShelf]));
    await db.as(fay, (q) => q("insert into public.club_wishlists (club_id) values ($1)", [club]));
  });

  it("tells the two people who share a book that they do", async () => {
    expect(await overlaps(dana)).toEqual(["Wanted By Two"]);
    expect(await overlaps(eli)).toEqual(["Wanted By Two"]);
  });

  it("shows what the others want, and leaves out private books and hidden shelves", async () => {
    expect(await titles(dana)).toEqual(["Wanted By Eli", "Wanted By Two"]);
    expect(await titles(eli)).toEqual(["Wanted By Dana", "Wanted By Two"]);
    // Fay hides their shelf, so nobody is shown their wish; they still see the open ones.
    expect(await titles(fay)).toEqual(["Wanted By Dana", "Wanted By Eli", "Wanted By Two"]);
    expect(await everyWish(outsider, club)).toEqual([]);
  });

  it("says nothing of a hidden shelf's wish until two other people want the book", async () => {
    const copy = await want(fay, single);
    // Eli and Fay both want it now: two people besides Dana.
    expect((await everyWish(dana, club)).find((r) => r.title === "Wanted By Eli")!.wanted_by.sort()).toEqual([eli, fay].sort());
    // Eli isn't told: besides them only Fay wants it, and Fay's shelf is hidden.
    expect(await titles(eli)).toEqual(["Wanted By Dana", "Wanted By Two"]);
    expect(await overlaps(eli)).toEqual(["Wanted By Two"]);
    await db.as(fay, (q) => q("delete from public.user_books where id = $1", [copy]));
  });

  it("follows the reader's own choice of who sees their shelf, and blocks", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'friends')", [eli]);
    expect(await titles(dana)).toEqual([]);
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [dana, eli]);
    expect(await titles(dana)).toEqual(["Wanted By Eli", "Wanted By Two"]);
    await db.admin("delete from public.user_settings where user_id = $1", [eli]);

    await db.as(fay, (q) => q("insert into public.blocks (blocked_id) values ($1)", [eli]));
    expect(await titles(fay)).toEqual(["Wanted By Dana", "Wanted By Two"]);
    await db.as(fay, (q) => q("delete from public.blocks where blocked_id = $1", [eli]));
  });

  it("lists what the club could vote on, your own wishes too, most wanted first", async () => {
    const forVote = (user: string) =>
      db.as(user, async (q) => (await q<Overlap>("select * from public.club_vote_books($1)", [club])).map((r) => r.title));
    const danas = await forVote(dana);
    expect(danas[0]).toBe("Wanted By Two");
    expect([...danas].sort()).toEqual(["Wanted By Dana", "Wanted By Eli", "Wanted By Two"]);
    // Fay sees their own wish; nobody else does.
    expect((await forVote(fay)).sort()).toEqual(["Wanted By Dana", "Wanted By Eli", "Wanted By Fay", "Wanted By Two"]);
    expect(await forVote(outsider)).toEqual([]);
  });

  it("takes turns between the members' lists, so a long one doesn't fill the vote", async () => {
    const extra: string[] = [];
    for (const n of [1, 2, 3]) extra.push(await want(dana, await book(`Dana's Pile ${n}`, [`Pile Writer ${n}`])));
    const rows = await db.as(dana, (q) => q<Overlap>("select * from public.club_vote_books($1, 3)", [club]));
    expect(rows.map((r) => r.title)).toEqual(expect.arrayContaining(["Wanted By Two", "Wanted By Eli"]));
    await db.as(dana, (q) => q("delete from public.user_books where id = any ($1)", [extra]));
  });

  it("starts a round with the books an admin ticks, and only ones they're shown", async () => {
    const [hidden] = await db.admin<{ id: string }>("select id from public.books where title = 'Wanted By Fay'");
    const start = (user: string, title: string | null, books: string[]) =>
      db.as(user, async (q) => (await q<{ id: string }>("select public.start_round($1, $2, 1, $3) as id", [club, title, books]))[0].id);
    await expect(start(eli, "Mine", [])).rejects.toThrow(/only club admins/);

    const round = await start(dana, "  ", [shared, single, hidden.id]);
    const noms = await db.as(eli, (q) =>
      q<{ title: string; pitch: string | null; from_overlap: boolean }>(
        "select b.title, n.pitch, n.from_overlap from public.round_nominations n join public.books b on b.id = n.book_id where n.round_id = $1 order by 1",
        [round],
      ),
    );
    expect(noms).toEqual([
      { title: "Wanted By Eli", pitch: null, from_overlap: false },
      { title: "Wanted By Two", pitch: "On 2 wishlists", from_overlap: true },
    ]);
    const [{ title }] = await db.admin<{ title: string }>("select title from public.book_rounds where id = $1", [round]);
    expect(title).toMatch(/^[A-Z][a-z]+ pick$/);
    await expect(start(dana, "Another", [])).rejects.toThrow(/book_rounds_one_open/);

    // The book on one list was the admin's own nomination, the one each member gets here.
    const own = await book("Dana's Own Nomination", ["Writer Six"]);
    const nominate = () =>
      db.as(dana, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [round, own]));
    await expect(nominate()).rejects.toThrow(/used all your nominations/);
    await db.as(dana, (q) => q("delete from public.round_nominations where round_id = $1 and not from_overlap", [round]));
    await nominate();
    await db.admin("delete from public.book_rounds where id = $1", [round]);
  });

  it("never puts the admin over their own nominations, however many they tick", async () => {
    const offered = await db.as(dana, (q) => q<Overlap>("select * from public.club_vote_books($1)", [club]));
    const alone = offered.filter((r) => r.wanted_count === 1);
    expect(alone.length).toBeGreaterThan(1);
    const [{ id: round }] = await db.as(dana, (q) =>
      q<{ id: string }>("select public.start_round($1, null, 1, $2) as id", [club, offered.map((r) => r.book_id)]),
    );
    const noms = await db.admin<{ pitch: string | null; from_overlap: boolean }>(
      "select pitch, from_overlap from public.round_nominations where round_id = $1",
      [round],
    );
    expect(noms).toHaveLength(offered.length);
    expect(noms.filter((n) => !n.from_overlap)).toEqual([{ pitch: null, from_overlap: false }]);
    expect(noms.filter((n) => n.pitch === "On 1 wishlist")).toHaveLength(alone.length - 1);
    // What's in the round isn't offered again.
    expect(await db.as(dana, (q) => q("select * from public.club_vote_books($1)", [club]))).toEqual([]);
    await db.admin("delete from public.book_rounds where id = $1", [round]);
  });

  it("puts a book wanted from the page on the shelf the member brought", async () => {
    const wish = (await everyWish(eli, club)).find((r) => r.title === "Wanted By Dana")!;
    await want(eli, wish.book_id);
    expect(await overlaps(eli)).toEqual(["Wanted By Two"]); // on Want to read, but Eli brought a shelf
    const put = (user: string) => db.as(user, (q) => q("select public.put_on_club_wishlist($1, $2)", [club, wish.book_id]));
    await put(eli);
    await put(eli); // twice is fine
    expect((await overlaps(eli)).sort()).toEqual(["Wanted By Dana", "Wanted By Two"]);
    // Somebody who brought their Want to read list has nothing more to do, and an outsider can't.
    await put(dana);
    await put(outsider);
    expect(await db.admin("select 1 from public.collection_books where collection_id = $1", [elisShelf])).toHaveLength(4);
  });
});
