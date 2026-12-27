import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/** The club library (20270401000300_club_library.sql): who sees it, who adds, who takes away, and what may stand on it. */

let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;

const COVER = (n: number) => `https://covers.openlibrary.org/b/id/${n}-L.jpg`;

async function book(title: string, free: { se?: string; librivox?: string; gutenberg?: string; comic?: boolean } = {}, cover: string | null = null) {
  const [row] = await db.admin<{ id: string }>(
    `insert into public.books (title, authors, standard_ebooks_id, librivox_id, gutenberg_id, comic_kind, cover_url)
     values ($1, '{A Writer}', $2, $3, $4, $5, $6) returning id`,
    [title, free.se ?? null, free.librivox ?? null, free.gutenberg ?? null, free.comic ? "collected" : null, cover],
  );
  return row.id;
}

const add = (user: string, bookId: string, club = clubId) =>
  db.as(user, (q) => q("insert into public.club_library_books (club_id, book_id) values ($1, $2)", [club, bookId]));
const shelf = (user: string) =>
  db.as(user, (q) => q<{ book_id: string; added_by: string | null }>("select book_id, added_by from public.club_library_books where club_id = $1 order by created_at", [clubId]));
const remove = (user: string, bookId: string) =>
  db.as(user, (q) => q("delete from public.club_library_books where club_id = $1 and book_id = $2 returning book_id", [clubId, bookId]));

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("shelf-owner@example.com");
  ana = await db.createUser("shelf-ana@example.com");
  ben = await db.createUser("shelf-ben@example.com");
  outsider = await db.createUser("shelf-out@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Shelvers') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member'), ($1, $3, 'member')", [clubId, ana, ben]);
});

afterAll(async () => {
  await db?.close();
});

describe("the club library", () => {
  it("lets any member add a free book, and shows it to the club only", async () => {
    const ebook = await book("Frankenstein", { se: "mary-shelley/frankenstein" });
    const audio = await book("Dracula", { librivox: "271" });
    await add(ana, ebook);
    await add(ben, audio);
    expect(await shelf(owner)).toEqual([
      { book_id: ebook, added_by: ana },
      { book_id: audio, added_by: ben },
    ]);
    expect(await shelf(outsider)).toEqual([]);
    await expect(db.as(null, (q) => q("select 1 from public.club_library_books"))).rejects.toThrow(/permission denied/);
  });

  it("turns away someone who isn't in the club", async () => {
    const b = await book("Persuasion", { se: "jane-austen/persuasion" });
    await expect(add(outsider, b)).rejects.toThrow(/row-level security/);
  });

  it("only takes books that are free for everyone", async () => {
    await expect(add(ana, await book("A New Novel"))).rejects.toThrow(/row-level security/);
    // Project Gutenberg also has books that are still in copyright.
    await expect(add(ana, await book("Only On Gutenberg", { gutenberg: "84" }))).rejects.toThrow(/row-level security/);
    await expect(add(ana, await book("A Comic", { librivox: "99", comic: true }))).rejects.toThrow(/row-level security/);
  });

  it("can't be filled in as somebody else, given another reason, or changed afterwards", async () => {
    const b = await book("Emma", { se: "jane-austen/emma" });
    await expect(
      db.as(ana, (q) => q("insert into public.club_library_books (club_id, book_id, added_by) values ($1, $2, $3)", [clubId, b, ben])),
    ).rejects.toThrow(/permission denied/);
    await expect(
      db.as(ana, (q) => q("insert into public.club_library_books (club_id, book_id, reason) values ($1, $2, 'bought_it')", [clubId, b])),
    ).rejects.toThrow(/permission denied/);
    await expect(db.admin("insert into public.club_library_books (club_id, book_id, reason) values ($1, $2, 'bought_it')", [clubId, b])).rejects.toThrow(/reason/);
    await expect(db.as(ana, (q) => q("update public.club_library_books set book_id = $1", [b]))).rejects.toThrow(/permission denied/);
  });

  it("holds a book once, whoever adds it again", async () => {
    const b = await book("Middlemarch", { se: "george-eliot/middlemarch" });
    await add(ana, b);
    await db.as(ben, (q) => q("insert into public.club_library_books (club_id, book_id) values ($1, $2) on conflict do nothing", [clubId, b]));
    expect((await shelf(ben)).filter((r) => r.book_id === b)).toEqual([{ book_id: b, added_by: ana }]);
  });

  it("lets whoever added a book, or an admin, take it off", async () => {
    const mine = await book("Walden", { se: "henry-david-thoreau/walden" });
    const other = await book("Moby-Dick", { se: "herman-melville/moby-dick" });
    await add(ana, mine);
    await add(ana, other);
    expect(await remove(ben, mine)).toHaveLength(0);
    expect(await remove(outsider, mine)).toHaveLength(0);
    expect(await remove(ana, mine)).toHaveLength(1);
    expect(await remove(owner, other)).toHaveLength(1);
  });

  it("no longer lets somebody who left take their books off, and keeps the books when an account goes", async () => {
    const leaver = await db.createUser("shelf-leaver@example.com");
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [clubId, leaver]);
    const b = await book("Ulysses", { se: "james-joyce/ulysses" });
    await add(leaver, b);
    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, leaver]);
    expect(await remove(leaver, b)).toHaveLength(0);
    await db.admin("delete from auth.users where id = $1", [leaver]);
    expect((await shelf(ana)).find((r) => r.book_id === b)).toEqual({ book_id: b, added_by: null });
  });

  it("stops at 200 books", async () => {
    const big = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Full Shelf') as id"))[0].id);
    await db.admin(
      `with b as (insert into public.books (title, authors, librivox_id) select 'Filler ' || n, '{A Writer}', (5000 + n)::text from generate_series(1, 200) n returning id)
       insert into public.club_library_books (club_id, book_id, added_by) select $1, id, $2 from b`,
      [big, owner],
    );
    await expect(add(owner, await book("One Too Many", { librivox: "9001" }), big)).rejects.toThrow(/club_library_full/);
  });
});

describe("the cover a shelf book wears", () => {
  const cover = async (user: string, bookId: string) =>
    (
      await db.as(user, (q) =>
        q<{ cover_url: string }>("select b.cover_url from public.club_library_books s cross join lateral public.shown_book(s) b where s.club_id = $1 and s.book_id = $2", [clubId, bookId]),
      )
    )[0].cover_url;

  it("is your own copy's, and the club's once the club reads it", async () => {
    const b = await book("The Time Machine", { se: "h-g-wells/the-time-machine" }, COVER(1));
    await add(ana, b);
    await db.as(ben, (q) => q("insert into public.user_books (book_id, status) values ($1, 'want_to_read')", [b]));
    await db.as(ben, (q) => q("select public.set_my_book_cover($1, $2)", [b, COVER(2)]));
    expect(await cover(ana, b)).toBe(COVER(1));
    expect(await cover(ben, b)).toBe(COVER(2));
    await db.admin("insert into public.club_books (club_id, book_id) values ($1, $2)", [clubId, b]);
    await db.admin("update public.club_books set cover_url = $3 where club_id = $1 and book_id = $2", [clubId, b, COVER(3)]);
    expect(await cover(ana, b)).toBe(COVER(3));
    expect(await cover(ben, b)).toBe(COVER(3));
  });
});

describe("when two entries become one", () => {
  it("the shelf follows, and a club that had both keeps the first", async () => {
    const other = await db.as(ben, async (q) => (await q<{ id: string }>("select public.create_club('Other') as id"))[0].id);
    const kept = await book("The Moonstone", { se: "wilkie-collins/the-moonstone" });
    const joined = await book("The Moonstone: A Romance", { librivox: "300" });
    await add(ben, kept);
    await add(ana, joined);
    await add(ben, joined, other);
    await db.admin("update public.club_library_books set created_at = now() - interval '1 day' where book_id = $1", [joined]);
    const [{ ok }] = await db.admin<{ ok: boolean }>("select app.join_books($1, $2, 'test') as ok", [kept, joined]);
    expect(ok).toBe(true);
    expect((await shelf(owner)).filter((r) => [kept, joined].includes(r.book_id))).toEqual([{ book_id: kept, added_by: ana }]);
    expect(await db.admin("select book_id from public.club_library_books where club_id = $1", [other])).toEqual([{ book_id: kept }]);
    // An app still showing the old entry adds the one that was kept.
    await db.admin("delete from public.club_library_books where club_id = $1", [other]);
    await add(ben, joined, other);
    expect(await db.admin("select book_id from public.club_library_books where club_id = $1", [other])).toEqual([{ book_id: kept }]);
  });
});

describe("add_free_editions", () => {
  const ids = async (b: string) =>
    (await db.admin("select standard_ebooks_id, librivox_id from public.books where id = $1", [b]))[0];
  const save = (b: string, se: string | null, librivox: string | null) => db.asServer((q) => q("select public.add_free_editions($1, $2, $3)", [b, se, librivox]));

  it("fills in what's missing, never changes what's there, and takes only real ids", async () => {
    const b = await book("Late Arrival", { librivox: "12" });
    await save(b, "https://evil.example/x", "13");
    expect(await ids(b)).toEqual({ standard_ebooks_id: null, librivox_id: "12" });
    await save(b, "a-writer/late-arrival", null);
    expect(await ids(b)).toEqual({ standard_ebooks_id: "a-writer/late-arrival", librivox_id: "12" });
  });

  it("is for the server only", async () => {
    const b = await book("Not Yours");
    await expect(db.as(ana, (q) => q("select public.add_free_editions($1, 'a/b', null)", [b]))).rejects.toThrow(/permission denied/);
  });
});
