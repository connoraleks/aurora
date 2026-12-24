import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// 20270318000100_help_me_pick.sql: two to four of a reader's books, voted on from a link.

let db: TestDb;
let reader: string;
let friend: string;
let blocked: string;
const books: string[] = [];
let secret: string;

interface Vote {
  code: string;
  name: string;
  closed: boolean;
  mine: boolean;
  voted_for: string | null;
  total: number;
  books: { id: string; title: string; cover_url: string | null; votes: number | null }[];
}

const OWN_COVER = "https://covers.openlibrary.org/b/id/42-L.jpg";
const browser = (n: number) => "browser-id-number-" + n;
const start = async (ids: string[], hours = 72, who = reader) =>
  (await db.as(who, (q) => q<{ v: Vote }>("select public.start_pick_vote($1::uuid[], $2) as v", [ids, hours])))[0].v;
const open = async (viewer: string | null, code: string, id: string | null = null) =>
  (await db.as(viewer, (q) => q<{ v: Vote | null }>("select public.pick_vote($1, $2) as v", [code, id])))[0].v;
const cast = async (viewer: string | null, code: string, book: string, id: string | null = null) =>
  (await db.as(viewer, (q) => q<{ v: Vote }>("select public.cast_pick_vote($1, $2, $3) as v", [code, book, id])))[0].v;
const close = (code: string, who = reader) => db.as(who, (q) => q("select public.close_pick_vote($1)", [code]));

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("pick-reader@example.com");
  friend = await db.createUser("pick-friend@example.com");
  blocked = await db.createUser("pick-blocked@example.com");
  await db.admin("update public.profiles set display_name = 'Page Reader' where id = $1", [reader]);
  await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [reader, blocked]);
  for (const [i, title] of ["One", "Two", "Three", "Four", "Five", "Secret"].entries()) {
    const [{ id }] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ($1, '{Someone}') returning id", [title]);
    await db.admin("insert into public.user_books (user_id, book_id, status, private, cover_url) values ($1, $2, 'want_to_read', $3, $4)", [reader, id, title === "Secret", i === 0 ? OWN_COVER : null]);
    if (title === "Secret") secret = id;
    else books.push(id);
  }
});

afterAll(async () => {
  await db.close();
});

describe("help me pick", () => {
  let code: string;

  it("takes two to four different books of the reader's own, none private", async () => {
    await expect(start([books[0]])).rejects.toThrow("pick_vote_needs_two_to_four");
    await expect(start(books)).rejects.toThrow("pick_vote_needs_two_to_four");
    await expect(start([books[0], books[0]])).rejects.toThrow("pick_vote_needs_two_to_four");
    await expect(start([])).rejects.toThrow("pick_vote_needs_two_to_four");
    await expect(start([books[0], secret])).rejects.toThrow("pick_vote_not_your_book");
    await expect(start([books[0], books[1]], 72, friend)).rejects.toThrow("pick_vote_not_your_book");
    await expect(start([books[0], books[1]], 5)).rejects.toThrow("pick_vote_bad_length");
    await expect(db.as(null, (q) => q("select public.start_pick_vote($1::uuid[], 72)", [books.slice(0, 2)]))).rejects.toThrow(/permission denied/);
  });

  it("shows the reader's books, in their order and covers, to anyone with the link", async () => {
    const vote = await start([books[1], books[0], books[2]]);
    code = vote.code;
    expect(vote).toMatchObject({ mine: true, closed: false, total: 0 });
    const seen = (await open(null, code))!;
    expect(seen).toMatchObject({ name: "Page Reader", mine: false, voted_for: null, total: 0 });
    expect(seen.books.map((b) => b.title)).toEqual(["Two", "One", "Three"]);
    expect(seen.books[1].cover_url).toBe(OWN_COVER);
    expect(await open(null, "000000000000")).toBeNull();
    expect(await open(blocked, code)).toBeNull();
  });

  it("keeps one vote open at a time", async () => {
    await expect(start([books[0], books[1]])).rejects.toThrow("pick_vote_already_open");
  });

  it("counts one vote each, which can be changed, and shows counts only after voting", async () => {
    expect((await open(null, code, browser(1)))!.books.map((b) => b.votes)).toEqual([null, null, null]);
    expect((await cast(null, code, books[0], browser(1))).books.map((b) => b.votes)).toEqual([0, 1, 0]);
    const changed = await cast(null, code, books[2], browser(1));
    expect(changed).toMatchObject({ voted_for: books[2], total: 1 });
    expect(changed.books.map((b) => b.votes)).toEqual([0, 0, 1]);
    await cast(null, code, books[2], browser(2));
    // Signed in, the account is the voter, whatever the browser says.
    await cast(friend, code, books[1], browser(1));
    await cast(friend, code, books[1], browser(3));
    const mine = (await db.as(reader, (q) => q<{ v: Vote }>("select public.my_pick_vote() as v")))[0].v;
    expect(mine.total).toBe(3);
    expect(mine.books.map((b) => b.votes)).toEqual([1, 0, 2]);
    expect((await open(null, code, browser(9)))!.books.map((b) => b.votes)).toEqual([null, null, null]);
  });

  it("turns away the reader, a blocked person, a book that isn't up and someone with no id", async () => {
    await expect(cast(reader, code, books[0])).rejects.toThrow("pick_vote_is_yours");
    await expect(cast(blocked, code, books[0])).rejects.toThrow("pick_vote_not_found");
    await expect(cast(friend, code, books[4])).rejects.toThrow("pick_vote_no_such_book");
    await expect(cast(null, code, books[0])).rejects.toThrow("pick_vote_no_voter");
    await expect(cast(null, code, books[0], "short")).rejects.toThrow("pick_vote_no_voter");
  });

  it("keeps the tables to their reader, and the ballots to nobody", async () => {
    const count = (who: string, table: string) => db.as(who, (q) => q("select 1 from public." + table)).then((r) => r.length);
    expect(await count(reader, "pick_votes")).toBe(1);
    expect(await count(reader, "pick_vote_books")).toBe(3);
    expect(await count(friend, "pick_votes")).toBe(0);
    expect(await count(friend, "pick_vote_books")).toBe(0);
    await expect(count(reader, "pick_vote_ballots")).rejects.toThrow(/permission denied/);
    await expect(db.as(null, (q) => q("select 1 from public.pick_votes"))).rejects.toThrow(/permission denied/);
    await expect(db.as(reader, (q) => q("update public.pick_votes set closes_at = now()"))).rejects.toThrow(/permission denied/);
    await expect(db.as(friend, (q) => q("insert into public.pick_vote_ballots (vote_id, voter, book_id) select id, 'sixteen-characters', $1 from public.pick_votes", [books[0]]))).rejects.toThrow(/permission denied/);
  });

  it("leaves off a book made private since, with its votes", async () => {
    await db.admin("update public.user_books set private = true where user_id = $1 and book_id = $2", [reader, books[2]]);
    const seen = (await open(null, code, browser(1)))!;
    expect(seen.books.map((b) => b.title)).toEqual(["Two", "One"]);
    expect(seen).toMatchObject({ total: 1, voted_for: null });
    await expect(cast(null, code, books[2], browser(4))).rejects.toThrow("pick_vote_no_such_book");
    await db.admin("update public.user_books set private = false where user_id = $1 and book_id = $2", [reader, books[2]]);
  });

  it("closes for its reader only, then shows everyone the count and takes no more", async () => {
    await expect(close(code, friend)).rejects.toThrow("pick_vote_not_found");
    await close(code);
    expect(await open(null, code)).toMatchObject({ closed: true, total: 3 });
    expect((await open(null, code))!.books.map((b) => b.votes)).toEqual([1, 0, 2]);
    await expect(cast(null, code, books[0], browser(5))).rejects.toThrow("pick_vote_closed");
  });

  it("can be asked again, and taken away by its reader only", async () => {
    const next = await start([books[3], books[4]], 24);
    await db.as(friend, (q) => q("select public.delete_pick_vote($1)", [next.code]));
    expect(await open(null, next.code)).not.toBeNull();
    await db.as(reader, (q) => q("select public.delete_pick_vote($1)", [next.code]));
    expect(await open(null, next.code)).toBeNull();
    expect((await db.as(reader, (q) => q<{ v: Vote }>("select public.my_pick_vote() as v")))[0].v.code).toBe(code);
  });

  it("stops at a thousand votes", async () => {
    const vote = await start([books[0], books[1]]);
    await db.admin("insert into public.pick_vote_ballots (vote_id, voter, book_id) select v.id, 'voter-number-' || lpad(n::text, 6, '0'), $2 from public.pick_votes v, generate_series(1, 1000) n where v.code = $1", [vote.code, books[0]]);
    await expect(cast(null, vote.code, books[1], browser(1))).rejects.toThrow("pick_vote_full");
  });
});
