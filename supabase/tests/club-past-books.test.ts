import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let admin: string;
let member: string;
let outsider: string;
let clubId: string;
let now: { year: number; month: number };

type Row = { id: string; title: string; status: string; read_year: number | null; read_month: number | null; is_favorite: boolean };
const shelf = (viewer: string) =>
  db.as(viewer, (q) =>
    q<Row>(
      `select cb.id, b.title, cb.status::text, cb.read_year, cb.read_month, cb.is_favorite
       from public.club_books cb join public.books b on b.id = cb.book_id where cb.club_id = $1 order by b.title`,
      [clubId],
    ),
  );
const one = async (title: string) => (await shelf(member)).find((r) => r.title === title)!;
const book = async (title: string, author = "A Writer") =>
  (await db.admin<{ id: string }>("insert into public.books (title, authors) values ($1, array[$2]) returning id", [title, author]))[0].id;
const add = async (user: string, books: { book_id: string; year?: number | null; month?: number | null }[]) =>
  (await db.as(user, (q) => q<{ n: number }>("select public.add_past_club_books($1, $2) as n", [clubId, JSON.stringify(books)])))[0].n;
const pick = (user: string, bookId: string, status: string) =>
  db.as(user, (q) => q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, $3::public.club_book_status) returning id", [clubId, bookId, status]));
const set = (user: string, id: string, what: string, values: unknown[]) => db.as(user, (q) => q<{ id: string }>(`update public.club_books set ${what} where id = $1 returning id`, [id, ...values]));
const favorite = (user: string, id: string, on = true) => db.as(user, (q) => q("select public.set_club_favorite($1, $2)", [id, on]));
const news = async () => ({
  notes: (await db.admin<{ n: number }>("select count(*)::int as n from public.notifications where kind = 'club_read'"))[0].n,
  lines: (await db.admin<{ n: number }>("select count(*)::int as n from public.messages where kind = 'event' and event ->> 'type' = 'book'"))[0].n,
});

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("past-owner@example.com");
  admin = await db.createUser("past-admin@example.com");
  member = await db.createUser("past-member@example.com");
  outsider = await db.createUser("past-outsider@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Tuesday Readers') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'admin'), ($1, $3, 'member')", [clubId, admin, member]);
  const today = new Date();
  now = { year: today.getUTCFullYear(), month: today.getUTCMonth() + 1 };
});

afterAll(async () => {
  await db?.close();
});

describe("books a club read before, or outside the app", () => {
  it("go on its shelf with when it read them, and nobody is told", async () => {
    const before = await news();
    expect(await add(admin, [{ book_id: await book("Dune"), year: 2024, month: 3 }, { book_id: await book("Emma"), year: 2023 }, { book_id: await book("Ulysses") }])).toBe(3);
    expect((await shelf(member)).map((r) => [r.title, r.status, r.read_year, r.read_month])).toEqual([
      ["Dune", "finished", 2024, 3],
      ["Emma", "finished", 2023, null],
      ["Ulysses", "finished", null, null],
    ]);
    expect(await news()).toEqual(before);
  });

  it("are added by the owner and admins only", async () => {
    const id = await book("Not Yours To Add");
    await expect(add(member, [{ book_id: id }])).rejects.toThrow(/only club admins/);
    await expect(add(outsider, [{ book_id: id }])).rejects.toThrow(/only club admins/);
    await expect(db.as(null, (q) => q("select public.add_past_club_books($1, '[]')", [clubId]))).rejects.toThrow(/permission denied/);
    expect(await shelf(outsider)).toEqual([]);
  });

  it("don't stand there twice, in any edition, and one waiting in Up next moves over", async () => {
    await pick(owner, await book("Middlemarch"), "upcoming");
    expect(await add(owner, [{ book_id: await book("Dune"), year: 1999 }, { book_id: await book("Middlemarch"), year: 2022 }])).toBe(1);
    expect((await shelf(owner)).filter((r) => r.title === "Dune")).toMatchObject([{ read_year: 2024, read_month: 3 }]);
    expect(await one("Middlemarch")).toMatchObject({ status: "finished", read_year: 2022, read_month: null });
  });

  it("can't be from the future, or have a month without a year", async () => {
    const id = await book("Tomorrow");
    await expect(add(owner, [{ book_id: id, year: now.year + 2 }])).rejects.toThrow(/in the future/);
    await expect(add(owner, [{ book_id: id, month: 3 }])).rejects.toThrow(/club_books_read_month/);
    await expect(add(owner, [{ book_id: id, year: 2020, month: 13 }])).rejects.toThrow();
    expect(await one("Tomorrow")).toBeUndefined();
  });

  it("can be given another month, or none, by an admin and nobody else", async () => {
    const { id } = await one("Emma");
    expect(await set(admin, id, "read_year = $2, read_month = $3", [2021, 11])).toHaveLength(1);
    expect(await one("Emma")).toMatchObject({ read_year: 2021, read_month: 11 });
    expect(await set(member, id, "read_year = $2", [1950])).toHaveLength(0);
    expect(await set(owner, id, "read_year = null, read_month = null", [])).toHaveLength(1);
    expect(await one("Emma")).toMatchObject({ read_year: null, read_month: null });
  });
});

describe("a book the club finishes in the app", () => {
  it("is dated that month, whoever's phone says so, and not before", async () => {
    const before = await news();
    const [{ id }] = await pick(owner, await book("Silas Marner"), "current");
    // This one is news.
    expect(await news()).toEqual({ notes: before.notes + 2, lines: before.lines + 1 });
    expect(await one("Silas Marner")).toMatchObject({ read_year: null });
    await set(admin, id, "status = 'finished'", []);
    expect(await one("Silas Marner")).toMatchObject({ read_year: now.year, read_month: now.month });
  });

  it("loses its date and its star while the club reads it again", async () => {
    const { id } = await one("Dune");
    await favorite(owner, id);
    await set(owner, id, "status = 'current'", []);
    expect(await one("Dune")).toMatchObject({ read_year: null, read_month: null, is_favorite: false });
    await set(owner, id, "status = 'finished'", []);
    expect(await one("Dune")).toMatchObject({ read_year: now.year, read_month: now.month, is_favorite: false });
  });
});

describe("the club's favorite", () => {
  const stars = async () => (await shelf(member)).filter((r) => r.is_favorite).map((r) => r.title);

  it("is one finished book, picked by the owner or an admin", async () => {
    await favorite(owner, (await one("Dune")).id);
    expect(await stars()).toEqual(["Dune"]);
    await favorite(admin, (await one("Emma")).id);
    expect(await stars()).toEqual(["Emma"]);
    // Taking back a star the book doesn't have changes nothing for the one that has it.
    await favorite(admin, (await one("Emma")).id, false);
    expect(await stars()).toEqual([]);
  });

  it("isn't a member's to pick, or a book the club hasn't finished", async () => {
    await expect(favorite(member, (await one("Emma")).id)).rejects.toThrow(/only club admins/);
    await expect(favorite(outsider, (await one("Emma")).id)).rejects.toThrow(/only club admins/);
    const [{ id }] = await pick(owner, await book("Next"), "upcoming");
    await expect(favorite(owner, id)).rejects.toThrow(/only club admins/);
    expect(await stars()).toEqual([]);
  });
});
