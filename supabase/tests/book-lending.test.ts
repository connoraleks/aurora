import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/** Lending book files in a club (20270404000300_book_file_lending.sql): the copies are counted right, and the switch turns it all off. */

type SharedFile = {
  id: string;
  copies: number;
  free: number;
  back_by: string | null;
  my_loan: { id: string; open: boolean } | null;
  loans: { id: string; user_id: string; recalled: boolean }[] | null;
  book: { title: string };
};
type Lending = { can_lend: boolean; servers: { id: string }[]; loans: { id: string; open: boolean; title: string }[]; lent: { out: number; copies: number }[] };

const KEY = "0123456789abcdef0123456789abcdef";
let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;
let otherClub: string;
let server: { id: string; secret: string };
let bookId: string;
let fileId: string;

const one = async <T>(user: string | null, sql: string, params: unknown[] = []) => (await db.as(user, (q) => q<{ v: T }>(`select ${sql} as v`, params)))[0].v;
const share = (copies = 1, club = clubId, book = bookId) => one<string>(owner, "public.share_book_file($1, $2, $3, $4, 'ebook', $5)", [club, server.id, KEY, book, copies]);
const files = async (user: string, club = clubId) => (await one<{ can_lend: boolean; files: SharedFile[] }>(user, "public.club_book_files($1)", [club])).files;
const borrow = (user: string, club = clubId) => one<string>(user, "public.borrow_book_file($1, $2)", [fileId, club]);
const PHONE = "11111111-1111-4111-8111-111111111111";
const IPAD = "22222222-2222-4222-8222-222222222222";
/** From a phone or iPad whose file is gone, or from the website (`null`). */
const giveBack = (user: string, loan: string, phone: string | null) => one(user, "public.return_book_file($1, $2)", [loan, phone]);
const ticket = (user: string, loan: string, phone = PHONE) => one<{ ticket: string; address: string } | null>(user, "public.loan_ticket($1, $2)", [loan, phone]);
const check = (t: string, secret = server.secret) =>
  db.asServer(async (q) => (await q<{ v: unknown }>("select public.check_book_ticket($1, $2, $3) as v", [server.id, secret, t]))[0].v);
const lending = (user: string) => one<Lending>(user, "public.my_book_lending()");

async function connect(user: string) {
  const code = await one<string>(user, "public.start_book_server_code()");
  return db.asServer(async (q) => (await q<{ v: { id: string; secret: string } | null }>("select public.connect_book_server($1, 'The den') as v", [code]))[0].v);
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("lend-owner@example.com");
  ana = await db.createUser("lend-ana@example.com");
  ben = await db.createUser("lend-ben@example.com");
  outsider = await db.createUser("lend-out@example.com");
  const club = (name: string) => one<string>(owner, "public.create_club($1)", [name]);
  clubId = await club("Lenders");
  otherClub = await club("Others");
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member'), ($1, $3, 'member'), ($4, $3, 'member')", [clubId, ana, ben, otherClub]);
  atFirst = await db.admin("select is_on, every_club from app.book_lending");
  await db.admin("insert into app.book_lending_clubs (club_id) values ($1)", [clubId]);
  bookId = (await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Ours to Lend', '{A Writer}') returning id"))[0].id;
  await db.admin("insert into public.user_books (user_id, book_id, status) values ($1, $2, 'want_to_read')", [owner, bookId]);
  server = (await connect(owner))!;
  await db.asServer((q) => q("select public.book_server_is_on($1, $2, 'https://books.example.com', 'http://192.168.1.20:13380')", [server.id, server.secret]));
});
afterAll(() => db?.close());

beforeEach(async () => {
  await db.admin("delete from public.shared_files");
  await db.admin("update app.book_lending set is_on = true, every_club = false");
  await db.admin("update public.user_books set status = 'want_to_read', private = false where user_id = $1", [owner]);
  fileId = await share();
});

let atFirst: unknown;

describe("connecting a computer", () => {
  it("takes a code once, and only while it is fresh", async () => {
    const code = await one<string>(ana, "public.start_book_server_code()");
    expect(code).toMatch(/^[A-HJKMNP-Z2-9]{8}$/);
    const use = (c: string) => db.asServer(async (q) => (await q<{ v: unknown }>("select public.connect_book_server($1, '') as v", [c]))[0].v);
    expect(await use(`${code.slice(0, 4)}-${code.slice(4).toLowerCase()}`)).toMatchObject({ secret: expect.any(String) });
    expect(await use(code)).toBeNull();
    const late = await one<string>(ana, "public.start_book_server_code()");
    await db.admin("update app.book_server_codes set expires_at = now() - interval '1 minute'");
    expect(await use(late)).toBeNull();
  });

  it("isn't offered to someone in no club that lends", async () => {
    await expect(connect(outsider)).rejects.toThrow(/lending_is_off/);
  });

  it("never gives away a secret, or somebody else's computer", async () => {
    await expect(db.as(owner, (q) => q("select secret_hash from public.book_servers"))).rejects.toThrow(/permission denied/);
    expect(await db.as(ana, (q) => q("select id from public.book_servers where owner_id = $1", [owner]))).toEqual([]);
    expect(await one(ana, "public.my_book_server_ticket($1)", [server.id])).toBeNull();
    for (const f of ["connect_book_server('a', 'b')", `check_book_ticket('${server.id}', 'a', 'b')`]) {
      await expect(db.as(ana, (q) => q(`select public.${f}`))).rejects.toThrow(/permission denied/);
      await expect(db.as(null, (q) => q(`select public.${f}`))).rejects.toThrow(/permission denied/);
    }
  });

  it("keeps only a web address and one at home", async () => {
    const on = (address: string | null, home: string | null) => db.asServer((q) => q("select public.book_server_is_on($1, $2, $3, $4)", [server.id, server.secret, address, home]));
    await expect(on("http://books.example.com", null)).rejects.toThrow(/book_servers_address/);
    await expect(on(null, "http://8.8.8.8:80")).rejects.toThrow(/book_servers_home_address/);
    await on("https://books.example.com", "http://10.0.0.4:13380");
  });
});

describe("the copies", () => {
  it("lends one copy to one reader at a time", async () => {
    expect(await files(ana)).toMatchObject([{ copies: 1, free: 1, my_loan: null, loans: null, book: { title: "Ours to Lend" } }]);
    const loan = await borrow(ana);
    expect(await borrow(ana)).toBe(loan);
    await expect(borrow(ben)).rejects.toThrow(/all_out/);
    expect(await files(ben)).toMatchObject([{ free: 0, back_by: expect.any(String), my_loan: null, loans: null }]);
    expect(await files(owner)).toMatchObject([{ loans: [{ user_id: ana, recalled: false }] }]);
    await giveBack(ana, loan, PHONE);
    await borrow(ben);
  });

  it("lends as many as its owner has", async () => {
    await share(2);
    await borrow(ana);
    await borrow(ben);
    expect(await files(owner)).toMatchObject([{ copies: 2, free: 0 }]);
  });

  it("keeps one for its owner while they read it", async () => {
    await db.admin("update public.user_books set status = 'reading' where user_id = $1", [owner]);
    expect(await files(ana)).toMatchObject([{ free: 0, back_by: null }]);
    await expect(borrow(ana)).rejects.toThrow(/all_out/);
    await share(2);
    await borrow(ana);
    await expect(borrow(ben)).rejects.toThrow(/all_out/);
  });

  it("counts a book once however many clubs it is shared with", async () => {
    await db.admin("update app.book_lending set every_club = true");
    expect(await share(1, otherClub)).toBe(fileId);
    await borrow(ana);
    await expect(borrow(ben, otherClub)).rejects.toThrow(/all_out/);
  });

  it("still counts a copy that was asked for back, until the phone says it is gone or its day has passed", async () => {
    const loan = await borrow(ana);
    await ticket(ana, loan);
    await one(owner, "public.recall_book_file($1)", [loan]);
    expect((await lending(ana)).loans).toMatchObject([{ id: loan, open: false }]);
    expect((await lending(owner)).lent).toMatchObject([{ out: 1, copies: 1, loans: [{ id: loan, user_id: ana, recalled: true }] }]);
    expect(await ticket(ana, loan)).toBeNull();
    await expect(borrow(ben)).rejects.toThrow(/all_out/);
    await expect(borrow(ana)).rejects.toThrow(/going_back/);
    await db.admin("update public.file_loans set due_at = now() - interval '1 second' where id = $1", [loan]);
    await borrow(ben);
  });

  it("a loan nobody's phone fetched is over at once", async () => {
    const loan = await borrow(ana);
    await giveBack(ana, loan, null);
    await borrow(ben);
  });

  it("a book on two of a reader's devices is back when it is gone from both", async () => {
    const loan = await borrow(ana);
    await ticket(ana, loan);
    await ticket(ana, loan, IPAD);
    await giveBack(ana, loan, PHONE);
    await giveBack(ana, loan, null);
    expect((await lending(ana)).loans).toMatchObject([{ id: loan, open: false }]);
    await expect(borrow(ben)).rejects.toThrow(/all_out/);
    await giveBack(ana, loan, IPAD);
    await borrow(ben);
  });

  it("lets no more than five of them in", async () => {
    const loan = await borrow(ana);
    for (const n of [1, 2, 3, 4, 5]) expect(await ticket(ana, loan, `${n}`.repeat(8) + "-0000-4000-8000-000000000000")).not.toBeNull();
    expect(await ticket(ana, loan, IPAD)).toBeNull();
    expect(await ticket(ana, loan, "11111111-0000-4000-8000-000000000000")).not.toBeNull();
  });

  it("still counts them when the computer is disconnected, and when the book is shared again", async () => {
    const loan = await borrow(ana);
    await ticket(ana, loan);
    const second = (await connect(owner))!;
    await db.admin("update public.shared_files set server_id = $1", [second.id]);
    await one(owner, "public.forget_book_server($1)", [second.id]);
    expect(await files(ana)).toEqual([]);
    expect((await lending(ana)).loans).toMatchObject([{ open: false }]);
    await share();
    await expect(borrow(ben)).rejects.toThrow(/all_out/);
  });

  it("nobody returns, recalls or changes what isn't theirs", async () => {
    const loan = await borrow(ana);
    await giveBack(ben, loan, PHONE);
    await one(ben, "public.recall_book_file($1)", [loan]);
    await one(ana, "public.set_shared_copies($1, 9)", [fileId]);
    await one(ana, "public.stop_sharing_file($1, $2)", [fileId, clubId]);
    expect((await lending(ana)).loans).toMatchObject([{ id: loan, open: true }]);
    expect(await files(owner)).toMatchObject([{ copies: 1 }]);
  });
});

describe("who gets in", () => {
  it("a ticket opens the one file that was borrowed, on that computer, while the loan is open", async () => {
    const loan = await borrow(ana);
    expect(await ticket(ben, loan)).toBeNull();
    const t = (await ticket(ana, loan))!;
    expect(t.address).toBe("https://books.example.com");
    expect(await check(t.ticket)).toEqual({ for: "loan", file: KEY });
    expect(await check(t.ticket, "wrong")).toBeNull();
    expect(await check("wrong")).toBeNull();
    await one(owner, "public.recall_book_file($1)", [loan]);
    expect(await check(t.ticket)).toBeNull();
  });

  it("its owner gets in to all of it", async () => {
    const mine = await one<{ ticket: string }>(owner, "public.my_book_server_ticket($1)", [server.id]);
    expect(await check(mine.ticket)).toEqual({ for: "owner" });
    await db.admin("update app.book_tickets set expires_at = now()");
    expect(await check(mine.ticket)).toBeNull();
  });

  it("only the club sees it, and not someone blocked", async () => {
    expect(await files(outsider)).toEqual([]);
    await expect(borrow(outsider)).rejects.toThrow(/not_shared/);
    const loan = await borrow(ana);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [owner, ana]);
    expect(await files(ana)).toEqual([]);
    expect(await ticket(ana, loan)).toBeNull();
    await db.admin("delete from public.blocks");
  });

  it("a loan ends when the borrower leaves the club", async () => {
    const loan = await borrow(ana);
    const t = (await ticket(ana, loan))!;
    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, ana]);
    expect(await check(t.ticket)).toBeNull();
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [clubId, ana]);
  });

  it("only takes a book its owner has in their library and doesn't keep private", async () => {
    const [other] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Not Mine', '{X}') returning id");
    await expect(share(1, clubId, other.id)).rejects.toThrow(/not_in_library/);
    await db.admin("update public.user_books set private = true where user_id = $1", [owner]);
    await expect(share()).rejects.toThrow(/book_is_private/);
    expect(await files(ana)).toEqual([]);
    await expect(one(ana, "public.share_book_file($1, $2, $3, $4, 'ebook', 1)", [clubId, server.id, KEY, bookId])).rejects.toThrow(/not_your_server/);
  });
});

describe("the switch", () => {
  it("starts on, for every club", () => expect(atFirst).toEqual([{ is_on: true, every_club: true }]));

  it("ends every loan at once and hides it all, and only operators turn it", async () => {
    const loan = await borrow(ana);
    const t = (await ticket(ana, loan))!;
    await expect(one(owner, "public.operator_set_book_lending(false, false)")).rejects.toThrow(/operators only/);
    await db.admin("insert into app.operators (user_id) values ($1)", [ben]);
    await one(ben, "public.operator_set_book_lending(false, true)");
    expect(await check(t.ticket)).toBeNull();
    expect(await ticket(ana, loan)).toBeNull();
    expect((await lending(ana)).loans).toMatchObject([{ open: false }]);
    expect(await one(ana, "public.club_book_files($1)", [clubId])).toEqual({ can_lend: false, files: [] });
    await expect(borrow(ben)).rejects.toThrow(/not_shared/);
  });

  it("is only on for the clubs that were chosen", async () => {
    await expect(share(1, otherClub)).rejects.toThrow(/lending_is_off/);
    await one(ben, "public.operator_set_club_lending($1, true)", [otherClub]);
    await share(1, otherClub);
    expect(await one(ben, "public.operator_book_lending()")).toMatchObject({ is_on: true, every_club: false, clubs: [{ name: "Lenders", allowed: true }, { name: "Others", allowed: true }] });
    await one(ben, "public.operator_set_club_lending($1, false)", [otherClub]);
    expect(await files(ben, otherClub)).toEqual([]);
  });
});
