import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/** Lending book files in a club (20270405000200_book_file_lending.sql): the copies are counted right, and the switch turns it all off. */

type Reader = { user_id: string | null; name: string | null; offline_until: string | null; wanted: boolean };
type SharedFile = {
  id: string;
  copies: number;
  free: number;
  readers: Reader[];
  my_request: { days: number; status: string } | null;
  requests: { id: string; user_id: string; days: number }[] | null;
  book: { title: string };
};
type Opened = { open: boolean; why?: string; readers?: Reader[]; way_in?: { ticket: string; address: string } | null };
type Lending = { can_lend: boolean; servers: { id: string }[]; offline: { file_id: string; phone: string; until: string; keep: boolean }[]; lent: { copies: number; readers: Reader[] }[] };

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
const PHONE = "11111111-1111-4111-8111-111111111111";
const IPAD = "22222222-2222-4222-8222-222222222222";
const open = (user: string, phone = PHONE) => one<Opened>(user, "public.open_book_file($1, $2)", [fileId, phone]);
const stillOpen = (user: string, phone = PHONE) => one<Opened>(user, "public.keep_book_open($1, $2)", [fileId, phone]);
const close = (user: string, phone = PHONE) => one(user, "public.close_book_file($1, $2)", [fileId, phone]);
const ticket = (user: string, phone = PHONE) => one<{ ticket: string } | null>(user, "public.book_file_ticket($1, $2)", [fileId, phone]);
/** This much later, as far as somebody's open book is concerned. */
const later = (user: string, time: string) => db.admin("update public.file_readers set seen_at = seen_at - $2::interval, offline_until = offline_until - $2::interval where reader_id = $1", [user, time]);
const ask = (user: string, days = 3) => one(user, "public.ask_for_offline($1, $2)", [fileId, days]);
async function answer(yes: boolean) {
  const [{ requests }] = await files(owner);
  await one(owner, "public.answer_offline_request($1, $2)", [requests![0].id, yes]);
}
const takeOffline = (user: string, phone = PHONE) => one<Opened>(user, "public.take_book_offline($1, $2)", [fileId, phone]);
async function goOffline(user: string, days = 3) {
  await ask(user, days);
  await answer(true);
  expect(await takeOffline(user)).toMatchObject({ open: true });
}
const told = async (user: string) => (await db.admin<{ kind: string }>("select kind from public.notifications where user_id = $1 and kind like 'file_%' order by created_at", [user])).map((n) => n.kind);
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
  await db.admin("delete from public.notifications");
  await db.admin("delete from app.notify_log");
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
  it("one copy is open for one reader at a time, and free the moment they close it", async () => {
    expect(await files(ana)).toMatchObject([{ copies: 1, free: 1, readers: [], my_request: null, requests: null, book: { title: "Ours to Lend" } }]);
    expect(await open(ana)).toMatchObject({ open: true, way_in: { address: "https://books.example.com" } });
    expect(await open(ben)).toMatchObject({ open: false, why: "in_use", readers: [{ user_id: ana, offline_until: null }] });
    expect(await files(ben)).toMatchObject([{ free: 0, readers: [{ user_id: ana, name: expect.any(String) }] }]);
    await close(ana);
    expect(await open(ben)).toMatchObject({ open: true });
  });

  it("as many can read as its owner has copies", async () => {
    await share(2);
    expect(await open(ana)).toMatchObject({ open: true });
    expect(await open(ben)).toMatchObject({ open: true });
    expect(await files(owner)).toMatchObject([{ copies: 2, free: 0 }]);
  });

  it("is free after a minute without a word, and theirs again when they come back to it", async () => {
    await open(ana);
    await later(ana, "50 seconds");
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    await later(ana, "50 seconds");
    expect(await open(ben)).toMatchObject({ why: "in_use" });
    await later(ana, "20 seconds");
    expect(await ticket(ana)).toBeNull();
    expect(await files(ben)).toMatchObject([{ free: 1, readers: [] }]);
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    await later(ana, "2 minutes");
    await open(ben);
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "in_use", readers: [{ user_id: ben }] });
  });

  it("its owner always gets in, and the borrower is closed at once", async () => {
    const { way_in } = await open(ana);
    expect(await open(owner)).toMatchObject({ open: true, way_in: null });
    expect(await check(way_in!.ticket)).toBeNull();
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "owner" });
    expect(await open(ana)).toMatchObject({ open: false, why: "in_use", readers: [{ user_id: owner }] });
    await close(owner);
    expect(await open(ana)).toMatchObject({ open: true });
  });

  it("closes only as many as the owner needs: the last to open one", async () => {
    await share(2);
    await open(ana);
    await db.admin("update public.file_readers set opened_at = opened_at - interval '1 minute'");
    await open(ben);
    await open(owner);
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    expect(await stillOpen(ben)).toMatchObject({ open: false, why: "owner" });
  });

  it("the owner's phone and iPad are one reader, and neither closes the other", async () => {
    await share(2);
    await open(owner);
    await open(owner, IPAD);
    expect(await stillOpen(owner)).toMatchObject({ open: true });
    expect(await stillOpen(owner, IPAD)).toMatchObject({ open: true });
    expect(await open(ana)).toMatchObject({ open: true });
  });

  it("follows a borrower to another of their devices", async () => {
    const { way_in } = await open(ana);
    expect(await open(ana, IPAD)).toMatchObject({ open: true });
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "other_phone" });
    expect(await check(way_in!.ticket)).toBeNull();
    await close(ana);
    expect(await stillOpen(ana, IPAD)).toMatchObject({ open: true });
  });

  it("counts a book once however many clubs it is shared with", async () => {
    await db.admin("update app.book_lending set every_club = true");
    expect(await share(1, otherClub)).toBe(fileId);
    await open(ana);
    expect(await files(ben, otherClub)).toMatchObject([{ free: 0 }]);
    // Out of the one club, and still in the other.
    await one(owner, "public.stop_sharing_file($1, $2)", [fileId, clubId]);
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "not_shared" });
    expect(await open(ben)).toMatchObject({ open: true });
  });

  it("says who has it, but no name to somebody they blocked", async () => {
    await share(2);
    await open(ana);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [ana, ben]);
    expect(await files(ben)).toMatchObject([{ free: 1, readers: [{ user_id: null, name: null }] }]);
    await db.admin("delete from public.blocks");
  });

  it("nobody closes, or changes, what isn't theirs", async () => {
    await open(ana);
    await close(ben);
    await one(ben, "public.ask_for_file_back($1, $2)", [fileId, ana]);
    await one(ana, "public.set_shared_copies($1, 9)", [fileId]);
    await one(ana, "public.stop_sharing_file($1, $2)", [fileId, clubId]);
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    expect(await files(owner)).toMatchObject([{ copies: 1 }]);
    expect(await db.as(ben, (q) => q("select * from public.file_readers"))).toEqual([]);
  });
});

describe("taking one offline", () => {
  it("takes the owner's yes, and then counts for its owner too", async () => {
    expect(await takeOffline(ana)).toMatchObject({ open: false, why: "not_allowed" });
    await ask(ana, 3);
    expect(await files(ana)).toMatchObject([{ my_request: { days: 3, status: "asked" }, requests: null, free: 1 }]);
    expect(await files(ben)).toMatchObject([{ my_request: null, requests: null }]);
    expect(await told(owner)).toEqual(["file_request"]);
    await answer(true);
    expect(await told(owner)).toEqual([]);
    expect(await told(ana)).toEqual(["file_lent"]);
    // Nothing is out before they save it.
    expect(await files(ana)).toMatchObject([{ my_request: { status: "allowed" }, free: 1 }]);
    const { way_in } = await takeOffline(ana);
    expect(await check(way_in!.ticket)).toEqual({ for: "reader", file: KEY });
    await later(ana, "2 days");
    expect(await open(owner)).toMatchObject({ open: false, why: "offline", readers: [{ user_id: ana, offline_until: expect.any(String) }] });
    expect(await open(ben)).toMatchObject({ why: "in_use" });
    expect((await lending(ana)).offline).toMatchObject([{ file_id: fileId, phone: PHONE, keep: true }]);
    // Reading it doesn't end it, and neither does closing it.
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    await close(ana);
    expect(await open(ana, IPAD)).toMatchObject({ open: false, why: "other_phone" });
    await later(ana, "1 day");
    expect((await lending(ana)).offline).toEqual([]);
    expect(await open(owner)).toMatchObject({ open: true });
  });

  it("a no is kept to itself, and can't be asked again that day", async () => {
    await ask(ana);
    await answer(false);
    expect(await told(ana)).toEqual([]);
    expect(await files(ana)).toMatchObject([{ my_request: { status: "declined" } }]);
    expect(await takeOffline(ana)).toMatchObject({ why: "not_allowed" });
    await expect(ask(ana)).rejects.toThrow(/said_no/);
    await db.admin("update public.file_requests set answered_at = now() - interval '25 hours'");
    await ask(ana, 7);
    expect(await files(owner)).toMatchObject([{ requests: [{ user_id: ana, days: 7 }] }]);
  });

  it("can be taken back before the answer, and a yes is good for a week", async () => {
    await ask(ana);
    await one(ana, "public.cancel_offline_request($1)", [fileId]);
    expect(await told(owner)).toEqual([]);
    expect(await files(owner)).toMatchObject([{ requests: [] }]);
    await ask(ana);
    await answer(true);
    await db.admin("update public.file_requests set answered_at = now() - interval '8 days'");
    expect(await takeOffline(ana)).toMatchObject({ why: "not_allowed" });
    await expect(ask(ana, 30)).rejects.toThrow(/file_requests_days/);
  });

  it("goes back early when the phone says it is gone", async () => {
    await goOffline(ana);
    await one(ana, "public.return_book_file($1, $2)", [fileId, IPAD]);
    expect(await open(ben)).toMatchObject({ why: "in_use" });
    await one(ana, "public.return_book_file($1, $2)", [fileId, PHONE]);
    expect(await open(ben)).toMatchObject({ open: true });
  });

  it("asked back, it is still out until the phone hears", async () => {
    await goOffline(ana);
    const back = await ticket(ana);
    await one(owner, "public.ask_for_file_back($1, $2)", [fileId, ana]);
    expect(await told(ana)).toEqual(["file_lent", "file_asked_back"]);
    expect(await check(back!.ticket)).toBeNull();
    expect((await lending(ana)).offline).toMatchObject([{ keep: false }]);
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "owner" });
    expect(await open(owner)).toMatchObject({ why: "offline", readers: [{ user_id: ana, wanted: true }] });
    await one(ana, "public.return_book_file($1, $2)", [fileId, PHONE]);
    expect(await open(owner)).toMatchObject({ open: true });
  });

  it("another yes adds its days", async () => {
    await goOffline(ana, 1);
    await ask(ana, 3);
    const before = Date.parse((await lending(ana)).offline[0].until);
    await answer(true);
    expect(Date.parse((await lending(ana)).offline[0].until) - before).toBe(3 * 86_400_000);
    expect(await files(ana)).toMatchObject([{ my_request: null }]);
  });

  it("still counts when the computer is disconnected and the book shared again", async () => {
    await goOffline(ana);
    const second = (await connect(owner))!;
    await db.admin("update public.shared_files set server_id = $1", [second.id]);
    await one(owner, "public.forget_book_server($1)", [second.id]);
    expect(await files(ana)).toEqual([]);
    expect((await lending(ana)).offline).toMatchObject([{ keep: false }]);
    await share();
    expect(await open(ben)).toMatchObject({ why: "in_use" });
  });

  it("the owner is only closed out by offline copies", async () => {
    await share(2);
    await goOffline(ana);
    await open(ben);
    expect(await open(owner)).toMatchObject({ open: true });
    expect(await stillOpen(ben)).toMatchObject({ why: "owner" });
    expect(await stillOpen(ana)).toMatchObject({ open: true });
  });
});

describe("who gets in", () => {
  it("a ticket opens the one file, on that computer, for the device that has it open", async () => {
    const { way_in } = await open(ana);
    expect(await ticket(ben)).toBeNull();
    expect(await ticket(ana, IPAD)).toBeNull();
    expect(await check(way_in!.ticket)).toEqual({ for: "reader", file: KEY });
    expect(await check((await ticket(ana))!.ticket)).toEqual({ for: "reader", file: KEY });
    expect(await check(way_in!.ticket, "wrong")).toBeNull();
    expect(await check("wrong")).toBeNull();
    await close(ana);
    expect(await check(way_in!.ticket)).toBeNull();
  });

  it("its owner gets in to all of it", async () => {
    const mine = await one<{ ticket: string }>(owner, "public.my_book_server_ticket($1)", [server.id]);
    expect(await check(mine.ticket)).toEqual({ for: "owner" });
    await db.admin("update app.book_tickets set expires_at = now()");
    expect(await check(mine.ticket)).toBeNull();
  });

  it("only the club sees it, and not someone blocked", async () => {
    expect(await files(outsider)).toEqual([]);
    expect(await open(outsider)).toEqual({ open: false, why: "not_shared", readers: [] });
    await expect(ask(outsider)).rejects.toThrow(/not_shared/);
    await open(ana);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [owner, ana]);
    expect(await files(ana)).toEqual([]);
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "not_shared" });
    await db.admin("delete from public.blocks");
  });

  it("a book closes when its reader leaves the club", async () => {
    const { way_in } = await open(ana);
    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, ana]);
    expect(await check(way_in!.ticket)).toBeNull();
    expect(await stillOpen(ana)).toMatchObject({ why: "not_shared" });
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

  it("closes every book at once and hides it all, and only operators turn it", async () => {
    await share(2);
    await goOffline(ben);
    const { way_in } = await open(ana);
    await expect(one(owner, "public.operator_set_book_lending(false, false)")).rejects.toThrow(/operators only/);
    await db.admin("insert into app.operators (user_id) values ($1)", [ben]);
    expect(await one(ben, "public.operator_book_lending()")).toMatchObject({ open: 2 });
    await one(ben, "public.operator_set_book_lending(false, true)");
    expect(await check(way_in!.ticket)).toBeNull();
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "not_shared" });
    expect((await lending(ben)).offline).toMatchObject([{ keep: false }]);
    expect(await one(ana, "public.club_book_files($1)", [clubId])).toEqual({ can_lend: false, files: [] });
    expect(await open(ana)).toMatchObject({ why: "not_shared" });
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
