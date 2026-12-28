import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/** Lending book files in a club (20270405000200_book_file_lending.sql, 20270405000400_one_copy_each.sql): the copies are counted right, and the switch turns it all off. */

type Reader = { user_id: string | null; name: string | null; offline_until: string | null; wanted: boolean };
type SharedFile = {
  id: string;
  owner_id: string;
  free: boolean;
  readers: Reader[];
  my_request: { days: number; status: string } | null;
  requests: { id: string; user_id: string; days: number }[] | null;
  book: { title: string };
};
type Opened = { open: boolean; file_id?: string; owner?: string | null; why?: string; readers?: Reader[]; url?: string | null };
type Lending = { can_lend: boolean; offline: { file_id: string; phone: string; until: string; keep: boolean }[]; lent: { cloud_key: string; readers: Reader[] }[] };

const KEY = "33333333-3333-4333-8333-333333333333";
const URL = "https://www.icloud.com/share/0abCdEfGhIjKlMnOpQrStUvWx#Shared_book";
let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;
let otherClub: string;
let bookId: string;
let fileId: string;

const one = async <T>(user: string | null, sql: string, params: unknown[] = []) => (await db.as(user, (q) => q<{ v: T }>(`select ${sql} as v`, params)))[0].v;
const share = (club = clubId, book = bookId) => one<string>(owner, "public.share_book_file($1, $2, $3, $4, 'ebook')", [club, KEY, URL, book]);
const files = async (user: string, club = clubId) => (await one<{ can_lend: boolean; files: SharedFile[] }>(user, "public.club_book_files($1)", [club])).files;
const PHONE = "11111111-1111-4111-8111-111111111111";
const IPAD = "22222222-2222-4222-8222-222222222222";
const open = (user: string, phone = PHONE) => one<Opened>(user, "public.open_book_file($1, $2)", [fileId, phone]);
const stillOpen = (user: string, phone = PHONE) => one<Opened>(user, "public.keep_book_open($1, $2)", [fileId, phone]);
const close = (user: string, phone = PHONE) => one(user, "public.close_book_file($1, $2)", [fileId, phone]);
/** This much later, as far as somebody's open book is concerned. */
const later = (user: string, time: string) => db.admin("update public.file_readers set seen_at = seen_at - $2::interval, offline_until = offline_until - $2::interval where reader_id = $1", [user, time]);
const ask = (user: string, days = 3) => one(user, "public.ask_for_offline($1, $2)", [fileId, days]);
async function answer(yes: boolean) {
  const requests = (await files(owner)).flatMap((f) => f.requests ?? []);
  await one(owner, "public.answer_offline_request($1, $2)", [requests[0].id, yes]);
}
const takeOffline = (user: string, phone = PHONE) => one<Opened>(user, "public.take_book_offline($1, $2)", [fileId, phone]);
async function goOffline(user: string, days = 3) {
  await ask(user, days);
  await answer(true);
  expect(await takeOffline(user)).toMatchObject({ open: true });
}
const told = async (user: string) => (await db.admin<{ kind: string }>("select kind from public.notifications where user_id = $1 and kind like 'file_%' order by created_at", [user])).map((n) => n.kind);
/** Ana has the book too, and shares it. */
const ANAS_URL = "https://www.icloud.com/share/0zYxWvUtSrQpOnMlKj#Shared_book";
async function anaShares(format = "ebook") {
  await db.admin("insert into public.user_books (user_id, book_id, status) values ($1, $2, 'finished') on conflict do nothing", [ana, bookId]);
  return one<string>(ana, "public.share_book_file($1, gen_random_uuid(), $2, $3, $4)", [clubId, ANAS_URL, bookId, format]);
}
const lending = (user: string) => one<Lending>(user, "public.my_book_lending()");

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

describe("the copies", () => {
  it("one copy is open for one reader at a time, and free the moment they close it", async () => {
    expect(await files(ana)).toMatchObject([{ free: true, readers: [], my_request: null, requests: null, book: { title: "Ours to Lend" } }]);
    expect(await open(ana)).toMatchObject({ open: true, url: URL });
    expect(await open(ben)).toMatchObject({ open: false, why: "in_use", readers: [{ user_id: ana, offline_until: null }] });
    expect(await files(ben)).toMatchObject([{ free: false, readers: [{ user_id: ana, name: expect.any(String) }] }]);
    await close(ana);
    expect(await open(ben)).toMatchObject({ open: true });
  });

  it("is free after a minute without a word, and theirs again when they come back to it", async () => {
    await open(ana);
    await later(ana, "50 seconds");
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    await later(ana, "50 seconds");
    expect(await open(ben)).toMatchObject({ why: "in_use" });
    await later(ana, "20 seconds");
    expect(await files(ben)).toMatchObject([{ free: true, readers: [] }]);
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    await later(ana, "2 minutes");
    await open(ben);
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "in_use", readers: [{ user_id: ben }] });
  });

  it("its owner always gets in, and the borrower is closed at once", async () => {
    await open(ana);
    expect(await open(owner)).toMatchObject({ open: true, url: null });
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "owner" });
    expect(await open(ana)).toMatchObject({ open: false, why: "in_use", readers: [{ user_id: owner }] });
    await close(owner);
    expect(await open(ana)).toMatchObject({ open: true });
  });

  it("the owner's phone and iPad are one reader, and neither closes the other", async () => {
    await open(owner);
    await open(owner, IPAD);
    expect(await stillOpen(owner)).toMatchObject({ open: true });
    expect(await stillOpen(owner, IPAD)).toMatchObject({ open: true });
    expect(await open(ana)).toMatchObject({ why: "in_use" });
  });

  it("follows a borrower to another of their devices", async () => {
    await open(ana);
    expect(await open(ana, IPAD)).toMatchObject({ open: true });
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "other_phone" });
    await close(ana);
    expect(await stillOpen(ana, IPAD)).toMatchObject({ open: true });
  });

  it("counts a book once however many clubs it is shared with", async () => {
    await db.admin("update app.book_lending set every_club = true");
    expect(await share(otherClub)).toBe(fileId);
    await open(ana);
    expect(await files(ben, otherClub)).toMatchObject([{ free: false }]);
    // Out of the one club, and still in the other.
    await one(owner, "public.stop_sharing_file($1, $2)", [fileId, clubId]);
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "not_shared" });
    expect(await open(ben)).toMatchObject({ open: true });
  });

  it("says who has it, but no name to somebody they blocked", async () => {
    await open(ana);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [ana, ben]);
    expect(await files(ben)).toMatchObject([{ free: false, readers: [{ user_id: null, name: null }] }]);
    await db.admin("delete from public.blocks");
  });

  it("names nobody whose reading the club can't see, except to themselves", async () => {
    const setting = (column: string, value: unknown) => db.admin(`insert into public.user_settings (user_id, ${column}) values ($1, $2) on conflict (user_id) do update set ${column} = excluded.${column}`, [ana, value]);
    const seen = async (user: string) => (await files(user))[0].readers[0];
    const nobody = { user_id: null, name: null };
    await open(ana);
    expect(await seen(ben)).toMatchObject({ user_id: ana });

    await setting("shelf_visibility", "only_me");
    for (const user of [ben, owner]) expect(await seen(user)).toMatchObject(nobody);
    expect((await open(ben)).readers).toMatchObject([nobody]);
    expect((await lending(owner)).lent[0].readers).toMatchObject([nobody]);
    expect(await seen(ana)).toMatchObject({ user_id: ana });
    await setting("shelf_visibility", "friends_and_clubs");

    await setting("show_reading_now", false);
    expect(await seen(ben)).toMatchObject(nobody);
    await setting("show_reading_now", true);

    await db.admin("insert into public.user_books (user_id, book_id, status, private) values ($1, $2, 'reading', true)", [ana, bookId]);
    expect(await seen(ben)).toMatchObject(nobody);
    await db.admin("delete from public.user_books where user_id = $1", [ana]);
    expect(await seen(ben)).toMatchObject({ user_id: ana });
  });

  it("the owner knows who has it offline with their own yes, and nobody else does", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [ana]);
    await goOffline(ana);
    expect((await files(owner))[0].readers).toMatchObject([{ user_id: ana }]);
    expect((await files(ben))[0].readers).toMatchObject([{ user_id: null, name: null }]);
    await db.admin("delete from public.user_settings where user_id = $1", [ana]);
  });

  it("nobody closes, or changes, what isn't theirs", async () => {
    await open(ana);
    await close(ben);
    await one(ben, "public.ask_for_file_back($1, $2)", [fileId, ana]);
    await one(ana, "public.stop_sharing_file($1, $2)", [fileId, clubId]);
    expect(await stillOpen(ana)).toMatchObject({ open: true });
    expect(await files(owner)).toHaveLength(1);
    expect(await db.as(ben, (q) => q("select * from public.file_readers"))).toEqual([]);
  });
});

describe("everyone who shares it adds a copy", () => {
  let cleo: string;
  beforeAll(async () => {
    cleo = await db.createUser("lend-cleo@example.com");
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [clubId, cleo]);
  });
  afterEach(() => db.admin("delete from public.user_books where user_id = $1", [ana]));
  afterAll(() => db.admin("delete from public.club_memberships where user_id = $1", [cleo]));

  it("two share it, two can borrow it, whichever they asked for", async () => {
    const anas = await anaShares();
    expect((await files(ben)).map((f) => f.free)).toEqual([true, true]);
    expect(await open(ben)).toMatchObject({ open: true, file_id: fileId, url: URL });
    // The same one asked for, and it's Ana's that opens.
    expect(await open(cleo)).toMatchObject({ open: true, file_id: anas, owner: expect.stringMatching(/ana/i), url: ANAS_URL });
    expect((await files(ben)).map((f) => f.free)).toEqual([false, false]);
    // One stops sharing, and there is one copy fewer.
    await close(ben);
    await one(owner, "public.stop_sharing_file($1)", [fileId]);
    expect(await open(ben)).toMatchObject({ open: false, why: "in_use", readers: [{ user_id: cleo }] });
    fileId = anas;
    await close(cleo);
    expect(await open(ben)).toMatchObject({ open: true });
  });

  it("says who has them all when none is free", async () => {
    await anaShares();
    await open(owner);
    await open(ben);
    expect((await open(cleo)).readers).toHaveLength(2);
  });

  it("opens another member's when the one asked for isn't shared any more", async () => {
    const anas = await anaShares();
    await one(owner, "public.stop_sharing_file($1)", [fileId]);
    expect(await open(ben)).toMatchObject({ open: true, file_id: anas });
  });

  it("nobody takes two: a second device goes on with the copy they have", async () => {
    const anas = await anaShares();
    await open(ben);
    const first = fileId;
    fileId = anas;
    expect(await open(ben, IPAD)).toMatchObject({ open: true, file_id: first });
    expect(await files(cleo)).toMatchObject(expect.arrayContaining([expect.objectContaining({ id: anas, free: true })]));
  });

  it("an owner closes the borrower of their own copy only", async () => {
    const anas = await anaShares();
    await open(ben);
    await open(cleo);
    expect(await open(owner)).toMatchObject({ open: true, file_id: fileId, url: null });
    expect(await stillOpen(ben)).toMatchObject({ open: false, why: "owner" });
    fileId = anas;
    expect(await stillOpen(cleo)).toMatchObject({ open: true });
  });

  it("an owner whose copy is out offline has a clubmate's free one, like anybody", async () => {
    const anas = await anaShares();
    await goOffline(ben);
    // Their own file is on their phone, so there is nowhere to send them.
    expect(await open(owner)).toMatchObject({ open: true, file_id: anas, url: null });
    fileId = anas;
    expect(await open(ana)).toMatchObject({ open: true });
    expect(await stillOpen(owner)).toMatchObject({ open: false, why: "owner" });
    const [{ id: mine }] = (await files(owner)).filter((f) => f.owner_id === owner);
    fileId = mine;
    expect(await open(owner)).toMatchObject({ open: false, why: "offline", readers: [{ user_id: ben }] });
  });

  it("another format is another book to borrow", async () => {
    await anaShares("audiobook");
    await open(ben);
    expect(await open(cleo)).toMatchObject({ open: false, why: "in_use" });
  });

  it("offline is a yes for one owner's copy", async () => {
    const anas = await anaShares();
    await ask(ben);
    await one(owner, "public.answer_offline_request($1, true)", [(await files(owner)).flatMap((f) => f.requests ?? [])[0].id]);
    expect(await one<Opened>(ben, "public.take_book_offline($1, $2)", [anas, PHONE])).toMatchObject({ why: "not_allowed" });
    await open(owner);
    expect(await takeOffline(ben)).toMatchObject({ open: false, why: "in_use" });
    await close(owner);
    expect(await takeOffline(ben)).toMatchObject({ open: true, file_id: fileId, url: URL });
  });
});

describe("taking one offline", () => {
  it("takes the owner's yes, and then counts for its owner too", async () => {
    expect(await takeOffline(ana)).toMatchObject({ open: false, why: "not_allowed" });
    await ask(ana, 3);
    expect(await files(ana)).toMatchObject([{ my_request: { days: 3, status: "asked" }, requests: null, free: true }]);
    expect(await files(ben)).toMatchObject([{ my_request: null, requests: null }]);
    expect(await told(owner)).toEqual(["file_request"]);
    await answer(true);
    expect(await told(owner)).toEqual([]);
    expect(await told(ana)).toEqual(["file_lent"]);
    // Nothing is out before they save it.
    expect(await files(ana)).toMatchObject([{ my_request: { status: "allowed" }, free: true }]);
    expect(await takeOffline(ana)).toMatchObject({ open: true, url: URL });
    // Its download goes on later: the same phone is told again where it is, and its days stay the same.
    const { until } = (await lending(ana)).offline[0];
    expect(await open(ana)).toMatchObject({ open: true, url: URL });
    expect((await lending(ana)).offline[0].until).toBe(until);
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
    await one(owner, "public.ask_for_file_back($1, $2)", [fileId, ana]);
    expect(await told(ana)).toEqual(["file_lent", "file_asked_back"]);
    expect(await open(ana)).toMatchObject({ open: false, why: "not_shared" });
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

  it("still counts when its owner stops sharing and shares it again", async () => {
    await goOffline(ana);
    await one(owner, "public.stop_sharing_file($1, $2)", [fileId, clubId]);
    expect(await files(ana)).toEqual([]);
    expect((await lending(ana)).offline).toMatchObject([{ keep: false }]);
    await share();
    expect(await open(ben)).toMatchObject({ why: "in_use" });
  });
});

describe("a share ends", () => {
  type Shared = { id: string; title: string; clubs: string[]; paused: string | null };
  const shared = (user = owner) => one<Shared[]>(user, "public.my_shared_books()");
  const leave = () => db.as(ben, (q) => q("delete from public.club_memberships where club_id = $1 and user_id = $2", [otherClub, ben]));
  const rejoin = () => db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [otherClub, ben]);
  const bens = async () => {
    await db.admin("insert into public.user_books (user_id, book_id, status) values ($1, $2, 'finished')", [ben, bookId]);
    return one<string>(ben, "public.share_book_file($1, $2, $3, $4, 'ebook')", [clubId, "55555555-5555-4555-8555-555555555555", URL, bookId]);
  };
  beforeEach(() => db.admin("insert into app.book_lending_clubs (club_id) values ($1)", [otherClub]));
  afterEach(async () => {
    await db.admin("delete from app.book_lending_clubs where club_id = $1", [otherClub]);
    await db.admin("delete from public.user_books where user_id = $1", [ben]);
  });

  it("when its owner leaves the club, and doesn't come back with them", async () => {
    fileId = await bens();
    await one(ben, "public.share_book_file($1, $2, $3, $4, 'ebook')", [otherClub, "55555555-5555-4555-8555-555555555555", URL, bookId]);
    expect(await shared(ben)).toMatchObject([{ clubs: ["Lenders", "Others"] }]);
    await leave();
    await rejoin();
    expect(await files(owner, otherClub)).toEqual([]);
    // The other club still has it.
    expect(await shared(ben)).toMatchObject([{ clubs: ["Lenders"] }]);
    expect(await open(ana)).toMatchObject({ open: true });
  });

  it("when the book leaves its owner's library, and their phone hears that nobody can open it", async () => {
    fileId = await bens();
    await open(ana);
    await db.as(ben, (q) => q("delete from public.user_books where book_id = $1", [bookId]));
    expect(await stillOpen(ana)).toMatchObject({ open: false, why: "not_shared" });
    expect((await lending(ben)).lent).toEqual([]);
    expect(await shared(ben)).toEqual([]);
    // Its owner's own copy of the same book is another one.
    expect(await shared()).toMatchObject([{ title: "Ours to Lend" }]);
  });

  it("when the book does, even after an import turned out to be another book", async () => {
    fileId = await bens();
    await db.admin("update public.user_books set needs_check = true, import_original = $2 where user_id = $1", [ben, { title: "Another Book Entirely", authors: ["Someone Else"] }]);
    const [entry] = await db.admin<{ id: string }>("select id from public.user_books where user_id = $1", [ben]);
    expect(await one(ben, "public.use_import_original($1)", [entry.id])).toBe(true);
    expect(await shared(ben)).toMatchObject([{ id: fileId, title: "Another Book Entirely", clubs: ["Lenders"] }]);
    await db.as(ben, (q) => q("delete from public.user_books where id = $1", [entry.id]));
    expect(await shared(ben)).toEqual([]);
  });

  it("not when its book is joined with another entry for it", async () => {
    const [kept] = await db.admin<{ id: string }>("insert into public.books (title) values ('Ours to Lend, Kept') returning id");
    const [joined] = await db.admin<{ id: string }>("insert into public.books (title) values ('Ours to Lend, Again') returning id");
    await db.admin("insert into public.user_books (user_id, book_id, status) values ($1, $2, 'finished')", [ben, joined.id]);
    fileId = await one<string>(ben, "public.share_book_file($1, $2, $3, $4, 'ebook')", [clubId, "55555555-5555-4555-8555-555555555555", URL, joined.id]);
    await db.admin("select app.join_books($1, $2, 'test')", [kept.id, joined.id]);
    expect(await shared(ben)).toMatchObject([{ id: fileId, title: "Ours to Lend, Kept", clubs: ["Lenders"] }]);
  });

  it("with what was asked about it", async () => {
    await ask(ana);
    await ask(ben);
    await answer(true);
    await one(owner, "public.stop_sharing_file($1)", [fileId]);
    expect(await told(owner)).toEqual([]);
    await share();
    expect((await files(owner))[0].requests).toEqual([]);
    expect(await takeOffline(ana)).toMatchObject({ why: "not_allowed" });
  });

  it("in every club at once, for its owner only", async () => {
    await share(otherClub);
    await one(ana, "public.stop_sharing_file($1)", [fileId]);
    expect(await shared()).toMatchObject([{ id: fileId, clubs: ["Lenders", "Others"], paused: null }]);
    await one(owner, "public.stop_sharing_file($1)", [fileId]);
    expect(await shared()).toEqual([]);
    expect(await files(ana)).toEqual([]);
  });

  it("and its owner can still see and end one that nobody can open right now", async () => {
    await db.admin("update public.user_books set private = true where user_id = $1", [owner]);
    expect(await shared()).toMatchObject([{ paused: "private" }]);
    await db.admin("update public.user_books set private = false where user_id = $1", [owner]);
    await db.admin("update app.book_lending set is_on = false");
    expect(await shared()).toMatchObject([{ paused: "off" }]);
    await one(owner, "public.stop_sharing_file($1)", [fileId]);
    expect(await shared()).toEqual([]);
    expect((await lending(owner)).lent).toEqual([]);
  });
});

describe("who gets in", () => {
  it("only says where it is to somebody who has a copy", async () => {
    await open(ana);
    expect((await open(ben)).url).toBeUndefined();
    expect(JSON.stringify([await files(ben), await files(owner), await lending(owner)])).not.toContain("icloud.com");
    await expect(db.as(owner, (q) => q("select cloud_url from public.shared_files"))).rejects.toThrow(/permission denied/);
    expect(await db.as(ana, (q) => q("select id from public.shared_files"))).toEqual([]);
  });

  it("only keeps an address at iCloud", async () => {
    const at = (url: string) => one(owner, "public.share_book_file($1, $2, $3, $4, 'ebook')", [clubId, KEY, url, bookId]);
    for (const url of ["http://www.icloud.com/share/0abCdEfGhI", "https://icloud.com.example.com/share/0abCdEfGhI", "https://example.com/icloud.com/0abCdEfGhI"]) {
      await expect(at(url)).rejects.toThrow(/shared_files_cloud_url/);
    }
  });

  it("tells its owner which copies in their iCloud are still shared", async () => {
    expect((await lending(owner)).lent).toMatchObject([{ cloud_key: KEY }]);
    const newer = "44444444-4444-4444-8444-444444444444";
    expect(await one(owner, "public.share_book_file($1, $2, $3, $4, 'ebook')", [clubId, newer, URL, bookId])).toBe(fileId);
    expect((await lending(owner)).lent).toMatchObject([{ cloud_key: newer }]);
    await one(owner, "public.stop_sharing_file($1, $2)", [fileId, clubId]);
    expect((await lending(owner)).lent).toEqual([]);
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
    await open(ana);
    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, ana]);
    expect(await stillOpen(ana)).toMatchObject({ why: "not_shared" });
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [clubId, ana]);
  });

  it("only takes a book its owner has in their library and doesn't keep private", async () => {
    const [other] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Not Mine', '{X}') returning id");
    await expect(share(clubId, other.id)).rejects.toThrow(/not_in_library/);
    await db.admin("update public.user_books set private = true where user_id = $1", [owner]);
    await expect(share()).rejects.toThrow(/book_is_private/);
    expect(await files(ana)).toEqual([]);
    await expect(one(ana, "public.share_book_file($1, $2, $3, $4, 'ebook')", [clubId, KEY, URL, bookId])).rejects.toThrow(/not_in_library/);
  });
});

describe("the switch", () => {
  it("starts on, for every club", () => expect(atFirst).toEqual([{ is_on: true, every_club: true }]));

  it("closes every book at once and hides it all, and only operators turn it", async () => {
    await goOffline(ben);
    await anaShares();
    fileId = (await files(owner)).find((f) => f.owner_id === ana)!.id;
    await open(owner);
    await expect(one(owner, "public.operator_set_book_lending(false, false)")).rejects.toThrow(/operators only/);
    await db.admin("insert into app.operators (user_id) values ($1)", [ben]);
    expect(await one(ben, "public.operator_book_lending()")).toMatchObject({ open: 2 });
    await one(ben, "public.operator_set_book_lending(false, true)");
    expect(await stillOpen(owner)).toMatchObject({ open: false, why: "not_shared" });
    expect((await lending(ben)).offline).toMatchObject([{ keep: false }]);
    expect(await one(owner, "public.club_book_files($1)", [clubId])).toEqual({ can_lend: false, files: [] });
    expect(await open(owner)).toMatchObject({ why: "not_shared" });
    await db.admin("delete from public.user_books where user_id = $1", [ana]);
  });

  it("is only on for the clubs that were chosen", async () => {
    await expect(share(otherClub)).rejects.toThrow(/lending_is_off/);
    await one(ben, "public.operator_set_club_lending($1, true)", [otherClub]);
    await share(otherClub);
    expect(await one(ben, "public.operator_book_lending()")).toMatchObject({ is_on: true, every_club: false, clubs: [{ name: "Lenders", allowed: true }, { name: "Others", allowed: true }] });
    await one(ben, "public.operator_set_club_lending($1, false)", [otherClub]);
    expect(await files(ben, otherClub)).toEqual([]);
  });
});
