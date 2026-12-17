import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let admin: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;
let clubBookId: string;
let bookId: string;

type Title = { key: string; amount: number; holders: string[] };
type Superlatives = { enabled: boolean; can_edit: boolean; members: number; since: string; titles: Title[] } | null;

const read = async (viewer: string, club = clubId) =>
  (await db.as(viewer, (q) => q<{ s: Superlatives }>("select public.club_superlatives($1) as s", [club])))[0].s;
const title = async (viewer: string, key: string) => (await read(viewer))?.titles.find((t) => t.key === key);
const setOn = (user: string, on: boolean) =>
  db.as(user, (q) => q<{ id: string }>("update public.clubs set superlatives = $2 where id = $1 returning id", [clubId, on]));

/** `count` comments by one member, written `ago` ago. */
async function comment(user: string, count: number, ago = "1 day", clubBook = clubBookId) {
  for (let i = 0; i < count; i++) {
    const [{ id }] = await db.as(user, (q) =>
      q<{ id: string }>("insert into public.comments (club_book_id, body, anchor_percent) values ($1, $2, 0) returning id", [clubBook, `Thought ${i + 1}`]),
    );
    await db.admin("update public.comments set created_at = now() - $2::interval where id = $1", [id, ago]);
  }
}

async function newBook(name: string) {
  return (await db.admin<{ id: string }>("insert into public.books (title, authors, page_count) values ($1, '{A Writer}', 300) returning id", [name]))[0].id;
}

/** A club pick this member finished `ago` ago. */
async function finishPick(user: string, name: string, ago = "3 days") {
  const book = await newBook(name);
  await db.admin("insert into public.club_books (club_id, book_id, status, added_by) values ($1, $2, 'finished', $3)", [clubId, book, owner]);
  await db.admin(
    "insert into public.user_books (user_id, book_id, status, progress_percent, finished_on) values ($1, $2, 'finished', 100, (now() - $3::interval)::date)",
    [user, book, ago],
  );
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("superlatives-owner@example.com");
  admin = await db.createUser("superlatives-admin@example.com");
  ana = await db.createUser("superlatives-ana@example.com");
  ben = await db.createUser("superlatives-ben@example.com");
  outsider = await db.createUser("superlatives-outsider@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Tuesday Readers') as id"))[0].id);
  const [adminCode, code] = await db.as(owner, async (q) => {
    const a = await q<{ code: string }>("insert into public.club_invites (club_id, role) values ($1, 'admin') returning code", [clubId]);
    const m = await q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 5) returning code", [clubId]);
    return [a[0].code, m[0].code];
  });
  await db.as(admin, (q) => q("select public.redeem_club_invite($1)", [adminCode]));
  await db.as(ana, (q) => q("select public.redeem_club_invite($1)", [code]));
  await db.as(ben, (q) => q("select public.redeem_club_invite($1)", [code]));
  bookId = await newBook("Piranesi");
  clubBookId = (
    await db.admin<{ id: string }>("insert into public.club_books (club_id, book_id, status, added_by) values ($1, $2, 'current', $3) returning id", [clubId, bookId, owner])
  )[0].id;
});

afterAll(async () => {
  await db?.close();
});

describe("club superlatives", () => {
  it("are off until the owner or an admin switches them on", async () => {
    const before = await read(ana);
    expect(before).toMatchObject({ enabled: false, can_edit: false, members: 4, titles: [] });
    expect((await read(owner))?.can_edit).toBe(true);
    expect(await setOn(ana, true)).toHaveLength(0);
    expect(await setOn(outsider, true)).toHaveLength(0);
    expect((await read(ana))?.enabled).toBe(false);
    expect(await setOn(admin, true)).toHaveLength(1);
    expect(await read(ana)).toMatchObject({ enabled: true, can_edit: false, titles: [] });
  });

  it("are for members only", async () => {
    expect(await read(outsider)).toBeNull();
    expect((await db.as(null, (q) => q<{ s: Superlatives }>("select public.club_superlatives($1) as s", [clubId])).catch(() => [{ s: null }]))[0].s).toBeNull();
  });

  it("name who talked most, once there is a real lead", async () => {
    await comment(ana, 2);
    await comment(ben, 1);
    expect(await title(owner, "talker")).toBeUndefined();
    await comment(ana, 1);
    expect(await title(owner, "talker")).toEqual({ key: "talker", amount: 3, holders: [ana] });
    // Everyone sees the same title, the holder too. Nobody else is ranked.
    expect(await title(ana, "talker")).toEqual({ key: "talker", amount: 3, holders: [ana] });
    expect((await read(ben))?.titles.map((t) => t.key)).toEqual(["talker"]);
  });

  it("leave out deleted and hidden comments, and anything older than 90 days", async () => {
    await comment(ben, 5, "91 days");
    expect((await title(owner, "talker"))?.holders).toEqual([ana]);
    await db.admin(
      "update public.comments set deleted_at = now(), body = '' where id = (select id from public.comments where author_id = $1 and created_at > now() - interval '90 days' limit 1)",
      [ana],
    );
    expect(await title(owner, "talker")).toBeUndefined();
    await comment(ana, 2);
    expect((await title(owner, "talker"))?.amount).toBe(4);
  });

  it("share a title between two, and give it to nobody when three are level", async () => {
    await comment(ben, 3);
    expect(await title(owner, "talker")).toEqual({ key: "talker", amount: 4, holders: [ana, ben].sort() });
    await comment(admin, 4);
    expect(await title(owner, "talker")).toBeUndefined();
    await comment(admin, 1);
    expect(await title(owner, "talker")).toEqual({ key: "talker", amount: 5, holders: [admin] });
  });

  it("name who came to the most meetings that have been held", async () => {
    const meetings = await db.admin<{ id: string }>(
      "insert into public.meetings (club_id, title, starts_at, timezone, created_by) values ($1, 'October', now() - interval '60 days', 'UTC', $2), ($1, 'November', now() - interval '30 days', 'UTC', $2), ($1, 'Next', now() + interval '5 days', 'UTC', $2) returning id",
      [clubId, owner],
    );
    const rsvp = (user: string, meeting: number, response = "going") =>
      db.admin("insert into public.meeting_rsvps (meeting_id, user_id, response) values ($1, $2, $3::public.rsvp_response)", [meetings[meeting].id, user, response]);
    await rsvp(ben, 0);
    await rsvp(ben, 1);
    await rsvp(ana, 0);
    await rsvp(ana, 1, "maybe");
    // A meeting that hasn't happened doesn't count yet.
    await rsvp(ana, 2);
    expect(await title(owner, "regular")).toEqual({ key: "regular", amount: 2, holders: [ben] });
  });

  it("name whose nomination won", async () => {
    const pick = await newBook("The Winner");
    const [round] = await db.as(owner, (q) => q<{ id: string }>("insert into public.book_rounds (club_id, title) values ($1, 'January') returning id", [clubId]));
    await db.as(ana, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [round.id, pick]));
    await db.as(ben, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [round.id, bookId]));
    // An open round names nobody.
    expect(await title(owner, "tastemaker")).toBeUndefined();
    await db.admin("update public.book_rounds set status = 'closed', winner_book_id = $2, closed_at = now() - interval '2 days' where id = $1", [round.id, pick]);
    expect(await title(owner, "tastemaker")).toEqual({ key: "tastemaker", amount: 1, holders: [ana] });
  });

  it("name who finished the most of the club's books, only among members who share their reading", async () => {
    await finishPick(ben, "Pick one");
    expect(await title(owner, "finisher")).toBeUndefined();
    await finishPick(ben, "Pick two");
    await finishPick(ben, "Pick long ago", "120 days");
    expect(await title(owner, "finisher")).toEqual({ key: "finisher", amount: 2, holders: [ben] });
    // Reading kept to yourself isn't counted, so it can't win.
    await finishPick(admin, "Pick three");
    await finishPick(admin, "Pick four");
    await finishPick(admin, "Pick five");
    expect((await title(owner, "finisher"))?.holders).toEqual([admin]);
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [admin]);
    expect((await title(owner, "finisher"))?.holders).toEqual([ben]);
    expect((await title(admin, "finisher"))?.holders).toEqual([ben]);
  });

  it("count reading only while it is shared with the club", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'friends') on conflict (user_id) do update set shelf_visibility = 'friends'", [ben]);
    // Ben now shares with friends only: his reading isn't counted, for him or anyone else.
    expect(await title(ben, "finisher")).toBeUndefined();
    expect(await title(owner, "finisher")).toBeUndefined();
    // What the club already sees of him (meetings) is still there.
    expect((await title(owner, "regular"))?.holders).toEqual([ben]);
    await db.admin("update public.user_settings set shelf_visibility = 'friends_and_clubs' where user_id = $1", [ben]);
    expect((await title(owner, "finisher"))?.holders).toEqual([ben]);
  });

  it("name who read the most pages", async () => {
    const book = await newBook("A long one");
    const copy = (
      await db.as(ana, (q) => q<{ id: string }>("insert into public.user_books (book_id, status, format, total_pages) values ($1, 'reading', 'ebook', 300) returning id", [book]))
    )[0].id;
    await db.as(ana, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 20)", [copy]));
    // 60 pages: not enough for a title.
    expect(await title(owner, "page_turner")).toBeUndefined();
    await db.as(ana, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 50)", [copy]));
    expect(await title(owner, "page_turner")).toEqual({ key: "page_turner", amount: 150, holders: [ana] });
  });

  it("leave out a title whose holder is in a block with the viewer", async () => {
    expect((await title(owner, "tastemaker"))?.holders).toEqual([ana]);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [owner, ana]);
    expect(await title(owner, "tastemaker")).toBeUndefined();
    expect((await title(ben, "tastemaker"))?.holders).toEqual([ana]);
    // Reading titles count nobody who is in a block with another member (as quests do).
    expect(await title(ben, "page_turner")).toBeUndefined();
    await db.admin("delete from public.blocks where blocker_id = $1 and blocked_id = $2", [owner, ana]);
  });

  it("come in a fixed order and go quiet when switched off", async () => {
    expect((await read(owner))?.titles.map((t) => t.key)).toEqual(["talker", "regular", "finisher", "page_turner", "tastemaker"]);
    expect(await setOn(owner, false)).toHaveLength(1);
    expect(await read(ben)).toMatchObject({ enabled: false, titles: [] });
  });

  it("hand out nothing in a club of fewer than three", async () => {
    const small = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Two of us') as id"))[0].id);
    const [invite] = await db.as(owner, (q) => q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [small]));
    await db.as(ana, (q) => q("select public.redeem_club_invite($1)", [invite.code]));
    await db.as(owner, (q) => q("update public.clubs set superlatives = true where id = $1", [small]));
    const pick = await newBook("Small pick");
    const [cb] = await db.admin<{ id: string }>("insert into public.club_books (club_id, book_id, status, added_by) values ($1, $2, 'current', $3) returning id", [small, pick, owner]);
    await comment(ana, 4, "1 day", cb.id);
    expect(await read(owner, small)).toMatchObject({ enabled: true, members: 2, titles: [] });
  });
});
