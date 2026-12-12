import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let me: string;
let friend: string;
let privateFriend: string;
let stranger: string;

interface Loved {
  match_key: string;
  book_id: string;
  title: string;
  lovers: { username: string; rating: number }[];
  lover_count: number;
  average_rating: string;
  moods: string[];
}

async function book(title: string, authors: string[], openLibraryId: string | null = null) {
  const [row] = await db.admin<{ id: string }>(
    "insert into public.books (title, authors, open_library_id) values ($1, $2, $3) returning id",
    [title, authors, openLibraryId],
  );
  return row.id;
}

async function rate(user: string, bookId: string, rating: number | null, moods: string[] = [], status = "finished") {
  await db.as(user, (q) =>
    q("insert into public.user_books (book_id, status, rating, moods) values ($1, $2, $3, $4)", [
      bookId,
      status,
      rating,
      moods,
    ]),
  );
}

const loved = (user: string) => db.as(user, (q) => q<Loved>("select * from public.friends_loved(20)"));

beforeAll(async () => {
  db = await createTestDb();
  me = await db.createUser("dv-me@example.com");
  friend = await db.createUser("dv-friend@example.com");
  privateFriend = await db.createUser("dv-private@example.com");
  stranger = await db.createUser("dv-stranger@example.com");
  for (const other of [friend, privateFriend]) {
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [
      me,
      other,
    ]);
  }
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [
    privateFriend,
  ]);
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone')", [stranger]);
});

afterAll(async () => {
  await db?.close();
});

describe("friends_loved", () => {
  it("suggests books friends rated 4 stars or more, with who loved them", async () => {
    const piranesi = await book("Piranesi", ["Susanna Clarke"], "OL20893680W");
    await rate(friend, piranesi, 9, ["mysterious", "reflective"]);
    const rows = await loved(me);
    expect(rows.map((r) => r.title)).toContain("Piranesi");
    const row = rows.find((r) => r.title === "Piranesi")!;
    expect(row.lover_count).toBe(1);
    expect(row.lovers[0].rating).toBe(9);
    expect(Number(row.average_rating)).toBe(4.5);
    expect(row.moods).toEqual(["mysterious", "reflective"]);
  });

  it("skips low ratings, private shelves and strangers", async () => {
    const meh = await book("Meh Book", ["A Writer"]);
    await rate(friend, meh, 6);
    const secret = await book("Secret Favourite", ["B Writer"]);
    await rate(privateFriend, secret, 10);
    const open = await book("Stranger Pick", ["C Writer"]);
    await rate(stranger, open, 10);
    const titles = (await loved(me)).map((r) => r.title);
    expect(titles).not.toContain("Meh Book");
    expect(titles).not.toContain("Secret Favourite");
    expect(titles).not.toContain("Stranger Pick");
  });

  it("skips books I already have, in any edition", async () => {
    const theirs = await book("The Hobbit", ["J. R. R. Tolkien"], "OL262758W");
    await rate(friend, theirs, 10);
    // My copy is another edition with no work id; the title key still matches.
    const mine = await book("The Hobbit: or There and Back Again", ["J.R.R. Tolkien"]);
    await rate(me, mine, null, [], "want_to_read");
    expect((await loved(me)).map((r) => r.title)).not.toContain("The Hobbit");
  });

  it("skips books I said are not for me", async () => {
    const dune = await book("Dune", ["Frank Herbert"], "OL893415W");
    await rate(friend, dune, 8);
    expect((await loved(me)).map((r) => r.title)).toContain("Dune");
    await db.as(me, (q) =>
      q("insert into public.discovery_dismissals (item_key, title) values ('ol:OL893415W', 'Dune')"),
    );
    expect((await loved(me)).map((r) => r.title)).not.toContain("Dune");
  });

  it("keeps each reader's dismissals private", async () => {
    const rows = await db.as(friend, (q) => q("select * from public.discovery_dismissals"));
    expect(rows).toEqual([]);
  });
});

describe("book_reader_stats", () => {
  it("hides the average until three people have rated", async () => {
    const b = await book("Small Book", ["D Writer"]);
    await rate(friend, b, 10, ["funny"]);
    await rate(stranger, b, 8, ["funny"]);
    let [stats] = await db.as(me, (q) =>
      q<{ ratings_count: number; average_rating: string | null; moods: string[] }>(
        "select * from public.book_reader_stats($1)",
        [b],
      ),
    );
    expect(stats.ratings_count).toBe(2);
    expect(stats.average_rating).toBeNull();
    expect(stats.moods).toEqual(["funny"]);
    await rate(privateFriend, b, 6);
    [stats] = await db.as(me, (q) => q("select * from public.book_reader_stats($1)", [b]));
    expect(Number(stats.average_rating)).toBe(4);
  });
});

describe("set_book_subjects", () => {
  it("keeps known genres only, and only fills a book once", async () => {
    const b = await book("Genre Test", ["E Writer"]);
    await db.as(me, (q) => q("select public.set_book_subjects($1, $2)", [b, ["fantasy", "made-up", "romance"]]));
    let [row] = await db.admin<{ subjects: string[] }>("select subjects from public.books where id = $1", [b]);
    expect(row.subjects).toEqual(["fantasy", "romance"]);
    await db.as(me, (q) => q("select public.set_book_subjects($1, $2)", [b, ["horror"]]));
    [row] = await db.admin("select subjects from public.books where id = $1", [b]);
    expect(row.subjects).toEqual(["fantasy", "romance"]);
  });
});

describe("club_wants", () => {
  it("lists club wishlist overlaps I don't have", async () => {
    const clubId = await db.as(
      me,
      async (q) => (await q<{ id: string }>("select public.create_club('Discoverers') as id"))[0].id,
    );
    const [{ code }] = await db.as(me, (q) =>
      q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [
        clubId,
      ]),
    );
    const a = await db.createUser("dv-a@example.com");
    const b = await db.createUser("dv-b@example.com");
    for (const u of [a, b]) {
      await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
      await db.as(u, (q) => q("insert into public.club_wishlists (club_id) values ($1)", [clubId]));
    }
    const wanted = await book("Circe", ["Madeline Miller"], "OL19740094W");
    for (const u of [a, b]) await rate(u, wanted, null, [], "want_to_read");
    const rows = await db.as(me, (q) =>
      q<{ title: string; club_name: string; wanted_count: number }>("select * from public.club_wants(20)"),
    );
    expect(rows).toEqual([expect.objectContaining({ title: "Circe", club_name: "Discoverers", wanted_count: 2 })]);
  });
});
