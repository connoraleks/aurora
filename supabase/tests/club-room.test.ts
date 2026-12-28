import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { KEEPSAKES } from "@/domain/shelf-look";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;
let first: string; // two editions of one work
let second: string;

type Shared = { id: string; title: string; cover_url: string | null; readers: string[] };
type Room = {
  since: string;
  founder: string | null;
  books_read: number;
  members: { id: string; this_year: number; all_time: number }[];
  shared_count: number;
  shared: Shared[];
} | null;

const read = async (viewer: string | null, club = clubId) =>
  (await db.as(viewer, (q) => q<{ r: Room }>("select public.club_room($1, 'UTC') as r", [club])))[0].r;
const titles = async (viewer: string) => (await read(viewer))!.shared.map((b) => b.title);

async function book(title: string, more: { cover?: string; issue?: boolean } = {}) {
  return (
    await db.admin<{ id: string }>(
      "insert into public.books (title, authors, page_count, cover_url, comic_kind) values ($1, '{A Writer}', 300, $2, $3::public.comic_kind) returning id",
      [title, more.cover ?? null, more.issue ? "issue" : null],
    )
  )[0].id;
}
const finish = (user: string, bookId: string, more: { on?: string; private?: boolean; cover?: string; status?: string } = {}) =>
  db.admin(
    "insert into public.user_books (user_id, book_id, status, progress_percent, finished_on, private, cover_url) values ($1, $2, $3, 100, $4::date, $5, $6)",
    [user, bookId, more.status ?? "finished", more.on ?? longAgo, more.private ?? false, more.cover ?? null],
  );
const ol = (id: number) => `https://covers.openlibrary.org/b/id/${id}-L.jpg`;
const longAgo = "2019-05-01";
const thisYear = `${new Date().getUTCFullYear()}-01-01`;

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("room-owner@example.com");
  ana = await db.createUser("room-ana@example.com");
  ben = await db.createUser("room-ben@example.com");
  outsider = await db.createUser("room-outsider@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Tuesday Readers') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member'), ($1, $3, 'member')", [clubId, ana, ben]);

  const all = await book("Everyone Read This", { cover: ol(100) });
  for (const user of [owner, ana, ben]) await finish(user, all, { on: "2020-05-01" });
  first = await book("Two Editions", { cover: ol(200) });
  second = await book("Two Editions", { cover: ol(201) });
  await finish(owner, first, { on: thisYear, cover: ol(999) });
  await finish(ana, second, { on: thisYear });
  // One reader, one still reading: not in common.
  const one = await book("Only Ana");
  await finish(ana, one);
  await finish(ben, one, { status: "reading" });
  // Kept private by one of the two.
  const secret = await book("Ben Keeps This Private");
  await finish(ana, secret);
  await finish(ben, secret, { private: true });
  // A single issue of a comic isn't a book.
  const issue = await book("Issue One", { issue: true });
  await finish(ana, issue);
  await finish(ben, issue);
});

afterAll(async () => {
  await db?.close();
});

describe("the club's room", () => {
  it("is for members only", async () => {
    expect(await read(outsider)).toBeNull();
    await expect(read(null)).rejects.toThrow(/permission denied/);
  });

  it("shows the books members have in common, most readers first, one row per work", async () => {
    const room = (await read(owner))!;
    expect(room.shared.map((b) => [b.title, b.readers.length])).toEqual([
      ["Everyone Read This", 3],
      ["Two Editions", 2],
    ]);
    expect(room.shared_count).toBe(2);
    expect(new Set(room.shared[1].readers)).toEqual(new Set([owner, ana]));
  });

  it("shows each viewer their own edition and cover, and the catalog's cover to the rest", async () => {
    const shared = async (viewer: string) => (await read(viewer))!.shared[1];
    expect(await shared(owner)).toMatchObject({ id: first, cover_url: ol(999) });
    expect(await shared(ana)).toMatchObject({ id: second, cover_url: ol(201) });
    expect((await shared(ben)).cover_url).not.toBe(ol(999));
  });

  it("never names a private copy, not even to its own reader", async () => {
    for (const viewer of [owner, ana, ben]) expect(await titles(viewer)).not.toContain("Ben Keeps This Private");
  });

  it("counts what each member has read, this year and altogether, without single issues", async () => {
    const room = (await read(owner))!;
    const of = (id: string) => room.members.find((m) => m.id === id);
    expect(of(owner)).toEqual({ id: owner, this_year: 1, all_time: 2 });
    expect(of(ana)).toEqual({ id: ana, this_year: 1, all_time: 4 });
    expect(of(ben)).toEqual({ id: ben, this_year: 0, all_time: 2 });
    expect(room.books_read).toBe(8);
    expect(room.founder).toBe(owner);
  });

  it("leaves out a member who hides their reading, except to themselves", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [ana]);
    const room = (await read(owner))!;
    expect(room.members.map((m) => m.id).sort()).toEqual([owner, ben].sort());
    expect(room.shared.map((b) => [b.title, b.readers.length])).toEqual([["Everyone Read This", 2]]);
    expect(room.books_read).toBe(4);
    expect(JSON.stringify(room)).not.toContain(ana);
    expect((await read(ana))!.shared_count).toBe(2);
    await db.admin("update public.user_settings set shelf_visibility = 'friends_and_clubs' where user_id = $1", [ana]);
  });

  it("leaves out a member in a block with the viewer, either way round", async () => {
    await db.as(ben, (q) => q("insert into public.blocks (blocked_id) values ($1)", [owner]));
    for (const [viewer, other] of [[owner, ben], [ben, owner]]) {
      const room = (await read(viewer))!;
      expect(room.members.map((m) => m.id)).not.toContain(other);
      expect(room.shared.flatMap((b) => b.readers)).not.toContain(other);
    }
    expect((await read(ana))!.shared[0].readers).toHaveLength(3);
    await db.admin("delete from public.blocks where blocker_id = $1", [ben]);
  });

  it("doesn't call someone who left the founder", async () => {
    const other = await db.as(outsider, async (q) => (await q<{ id: string }>("select public.create_club('Left Behind') as id"))[0].id);
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'admin')", [other, ana]);
    await db.admin("update public.club_memberships set role = 'owner' where club_id = $1 and user_id = $2", [other, ana]).catch(() => undefined);
    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [other, outsider]);
    expect(await read(ana, other)).toMatchObject({ founder: null, shared: [], shared_count: 0 });
  });
});

describe("decorating the room", () => {
  const decorate = (user: string, keepsakes: string[], shelf = "oak") =>
    db.as(user, (q) => q<{ id: string }>("update public.clubs set room_shelf = $2, room_keepsakes = $3 where id = $1 returning id", [clubId, shelf, keepsakes]));
  const look = async () =>
    (await db.admin<{ room_shelf: string; room_keepsakes: string[] }>("select room_shelf, room_keepsakes from public.clubs where id = $1", [clubId]))[0];
  const earn = (user: string, stamp: string) => db.admin("insert into public.user_achievements (user_id, key, level) values ($1, $2, 1)", [user, stamp]);

  it("starts as glass with a candle and a plant", async () => {
    expect(await look()).toEqual({ room_shelf: "glass", room_keepsakes: ["candle", "plant"] });
  });

  it("is for the owner and admins", async () => {
    expect(await decorate(ana, ["plant"])).toHaveLength(0);
    expect(await decorate(owner, ["plant"])).toHaveLength(1);
    expect(await look()).toEqual({ room_shelf: "oak", room_keepsakes: ["plant"] });
  });

  it("takes two keepsakes at most, known ones, none twice, on a shelf there is", async () => {
    await expect(decorate(owner, ["plant", "candle", "mug"])).rejects.toThrow();
    await expect(decorate(owner, ["plant", "plant"])).rejects.toThrow(/clubs_room_keepsakes/);
    await expect(decorate(owner, ["throne"])).rejects.toThrow();
    await expect(decorate(owner, [], "none")).rejects.toThrow(/clubs_room_shelf/);
    expect(await decorate(owner, [])).toHaveLength(1);
  });

  it("asks for a stamp for everything but the plant and the candle", async () => {
    for (const k of KEEPSAKES) {
      const attempt = decorate(owner, [k]);
      if (k === "plant" || k === "candle") expect(await attempt).toHaveLength(1);
      else await expect(attempt).rejects.toThrow(/not earned/);
    }
    await earn(owner, "regular");
    expect(await decorate(owner, ["cat", "plant"])).toHaveLength(1);
  });

  it("keeps what another admin put out", async () => {
    await db.admin("update public.club_memberships set role = 'admin' where club_id = $1 and user_id = $2", [clubId, ana]);
    expect(await decorate(ana, ["cat", "candle"], "walnut")).toHaveLength(1);
    expect(await decorate(ana, ["candle"])).toHaveLength(1);
    // Once put away, it takes someone who has earned it to bring it back.
    await expect(decorate(ana, ["cat"])).rejects.toThrow(/not earned/);
  });

  it("can't be got around by making a club with one already out", async () => {
    await expect(
      db.as(ben, (q) => q("insert into public.clubs (name, room_keepsakes) values ('Sneaky', '{trophy}')")),
    ).rejects.toThrow();
  });
});
