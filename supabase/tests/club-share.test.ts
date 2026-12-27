import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/** Sharing a club's vote and Up next (migration 20270404000270). */

let db: TestDb;
let owner: string;
let admin: string;
let member: string;
let outsider: string;
let clubId: string;
let books: string[];

type Showing = {
  stage: string;
  title: string | null;
  total: number;
  can_share?: boolean;
  books: Record<string, unknown>[];
};

const share = (who: string, club = clubId) =>
  db.as(who, async (q) => (await q<{ code: string }>("select public.share_club_link($1) as code", [club]))[0].code);
const seen = (who: string) =>
  db.as(who, async (q) => (await q<{ s: Showing | null }>("select public.club_showing($1) as s", [clubId]))[0].s);
const preview = (who: string | null, code: string) =>
  db.as(who, async (q) => (await q<{ club_id: string; club_name: string; role: string; showing: Showing | null }>("select * from public.preview_club_invite($1)", [code]))[0]);
const join = (who: string, code: string) => db.as(who, (q) => q("select public.redeem_club_invite($1)", [code]));
const membersShare = (who: string, on: boolean) =>
  db.as(who, (q) => q("update public.clubs set members_share = $2 where id = $1 returning id", [clubId, on]));
const startRound = () => db.as(owner, async (q) => (await q<{ id: string }>("select public.start_round($1, 'February pick') as id", [clubId]))[0].id);
const nominate = (who: string, round: string, book: string, pitch: string | null = null) =>
  db.as(who, (q) => q("insert into public.round_nominations (round_id, book_id, pitch) values ($1, $2, $3)", [round, book, pitch]));

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("share-owner@example.com", { full_name: "Olive Owner" });
  admin = await db.createUser("share-admin@example.com", { full_name: "Ada Admin" });
  member = await db.createUser("share-member@example.com", { full_name: "Mo Member" });
  outsider = await db.createUser("share-outsider@example.com", { full_name: "Otto Outside" });
  books = (
    await db.admin<{ id: string }>(
      `insert into public.books (title, authors, page_count, subjects, cover_url)
       values ('Night Ferry', '{Ines Okafor}', 256, '{mystery}', 'https://covers.openlibrary.org/b/id/1-L.jpg'),
              ('Ember Season', '{Cal Whitmore}', 288, '{}', null),
              ('Salt and Signal', '{June Park}', null, '{}', null)
       returning id`,
    )
  ).map((r) => r.id);
});

afterAll(async () => {
  await db?.close();
});

// A club of its own for every test: links, rounds and the switch don't carry over.
beforeEach(async () => {
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('The Night Owls') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'admin'), ($1, $3, 'member')", [clubId, admin, member]);
});

describe("who may share", () => {
  it("is the owner and admins, until an admin lets every member", async () => {
    expect(await share(owner)).toMatch(/^[A-Z2-9]{10}$/);
    expect(await share(admin)).toMatch(/^[A-Z2-9]{10}$/);
    await expect(share(member)).rejects.toThrow(/club_share_not_allowed/);
    expect((await seen(member))?.can_share).toBe(false);

    expect(await membersShare(member, true)).toHaveLength(0);
    expect(await membersShare(admin, true)).toHaveLength(1);
    expect((await seen(member))?.can_share).toBe(true);
    expect(await share(member)).toMatch(/^[A-Z2-9]{10}$/);
  });

  it("is nobody outside the club, whatever the switch says", async () => {
    await membersShare(owner, true);
    await expect(share(outsider)).rejects.toThrow(/club_share_not_allowed/);
    expect(await seen(outsider)).toBeNull();
    await expect(db.as(null, (q) => q("select public.share_club_link($1)", [clubId]))).rejects.toThrow(/permission denied/);
    await expect(db.as(null, (q) => q("select public.club_showing($1)", [clubId]))).rejects.toThrow(/permission denied/);
  });
});

describe("the link", () => {
  it("is one per person, made again when it's nearly over, nearly used up or revoked", async () => {
    const first = await share(owner);
    expect(await share(owner)).toBe(first);
    expect(await share(admin)).not.toBe(first);

    await db.admin("update public.club_invites set expires_at = now() + interval '3 days' where code = $1", [first]);
    const second = await share(owner);
    expect(second).not.toBe(first);
    await db.admin("update public.club_invites set use_count = 95 where code = $1", [second]);
    const third = await share(owner);
    expect(third).not.toBe(second);
    await db.as(admin, (q) => q("update public.club_invites set revoked_at = now() where code = $1", [third]));
    expect(await share(owner)).not.toBe(third);
  });

  it("lets someone join as a member, and an admin sees it with the other links", async () => {
    await membersShare(owner, true);
    const code = await share(member);
    const listed = await db.as(admin, (q) => q<{ code: string; for_share: boolean; role: string }>("select code, for_share, role from public.club_invites where club_id = $1", [clubId]));
    expect(listed).toEqual([{ code, for_share: true, role: "member" }]);
    await join(outsider, code);
    const [joined] = await db.admin<{ role: string }>("select role from public.club_memberships where club_id = $1 and user_id = $2", [clubId, outsider]);
    expect(joined.role).toBe("member");
  });

  it("stops when members' sharing is switched off, but an admin's goes on", async () => {
    await membersShare(owner, true);
    const [theirs, mine] = [await share(member), await share(owner)];
    await membersShare(owner, false);
    expect(await preview(null, theirs)).toBeUndefined();
    await expect(join(outsider, theirs)).rejects.toThrow(/invalid or expired/);
    expect(await preview(null, mine)).toBeDefined();
  });

  it("stops when the person who shared it leaves, is removed or is no longer an admin", async () => {
    await membersShare(owner, true);
    const left = await share(member);
    await db.as(member, (q) => q("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, member]));
    expect(await preview(null, left)).toBeUndefined();

    const admins = await share(admin);
    // Still allowed as a member while the switch is on.
    await db.as(owner, (q) => q("select public.set_club_member_role($1, $2, 'member')", [clubId, admin]));
    expect(await preview(null, admins)).toBeDefined();
    await membersShare(owner, false);
    expect(await preview(null, admins)).toBeUndefined();

    await db.as(owner, (q) => q("select public.set_club_member_role($1, $2, 'admin')", [clubId, admin]));
    const again = await share(admin);
    await db.as(owner, (q) => q("select public.set_club_member_role($1, $2, 'member')", [clubId, admin]));
    expect(await preview(null, again)).toBeUndefined();
  });

  it("leaves ordinary invites alone when their maker leaves, and doesn't stand in a club's way when it's deleted", async () => {
    const [plain] = await db.as(admin, (q) => q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]));
    await share(admin);
    await db.as(admin, (q) => q("delete from public.club_memberships where club_id = $1 and user_id = $2", [clubId, admin]));
    expect(await preview(null, plain.code)).toBeDefined();
    await share(owner);
    await db.as(owner, (q) => q("delete from public.clubs where id = $1", [clubId]));
    expect(await db.admin("select 1 from public.club_invites where club_id = $1", [clubId])).toHaveLength(0);
  });
});

describe("what the link shows", () => {
  it("is Up next while no round is open, in the club's covers", async () => {
    await db.as(owner, (q) => q("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'upcoming')", [clubId, books[1]]));
    await db.as(owner, (q) => q("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'upcoming')", [clubId, books[0]]));
    await db.admin("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'finished')", [clubId, books[2]]);
    await db.admin("update public.club_books set cover_url = 'https://covers.openlibrary.org/b/id/9-L.jpg' where club_id = $1 and book_id = $2", [clubId, books[0]]);
    const { showing } = await preview(null, await share(owner));
    expect(showing).toMatchObject({ stage: "up_next", title: null, total: 2 });
    expect(showing!.books.map((b) => b.title)).toEqual(["Night Ferry", "Ember Season"]);
    expect(showing!.books[0]).toMatchObject({ page_count: 256, subjects: ["mystery"], cover_url: "https://covers.openlibrary.org/b/id/9-L.jpg" });
  });

  it("follows the round: suggesting, then voting, then Up next again", async () => {
    const code = await share(owner);
    const round = await startRound();
    expect((await preview(null, code)).showing).toMatchObject({ stage: "nominating", title: "February pick", total: 0, books: [] });
    await nominate(owner, round, books[0]);
    await nominate(member, round, books[1]);
    expect((await preview(null, code)).showing).toMatchObject({ stage: "nominating", total: 2 });
    await db.as(owner, (q) => q("select public.advance_round($1)", [round]));
    expect((await preview(outsider, code)).showing).toMatchObject({ stage: "voting", total: 2 });
    await db.as(member, (q) => q("insert into public.round_ballots (round_id, ranking) select $1, array_agg(id) from public.round_nominations where round_id = $1", [round]));
    await db.as(owner, (q) => q("select public.advance_round($1)", [round]));
    expect((await preview(null, code)).showing?.stage).toBe("up_next");
  });

  it("never says who is in the club, who suggested what, what they wrote or how the vote stands", async () => {
    const round = await startRound();
    await nominate(member, round, books[0], "Trust me on this one");
    await nominate(owner, round, books[1]);
    await db.as(owner, (q) => q("select public.advance_round($1)", [round]));
    const [n] = await db.admin<{ id: string }>("select id from public.round_nominations where round_id = $1 and book_id = $2", [round, books[1]]);
    await db.as(member, (q) => q("insert into public.round_ballots (round_id, ranking) values ($1, $2)", [round, [n.id]]));

    const shown = await preview(null, await share(owner));
    expect(Object.keys(shown.showing!).sort()).toEqual(["books", "stage", "title", "total"]);
    for (const book of shown.showing!.books) {
      expect(Object.keys(book).sort()).toEqual(["authors", "comic_kind", "cover_url", "id", "page_count", "subjects", "title"]);
    }
    const everything = JSON.stringify(shown);
    for (const secret of ["Mo Member", "Olive Owner", "Trust me", member, owner, n.id]) expect(everything).not.toContain(secret);
    // In the order they were suggested, not by votes.
    expect(shown.showing!.books.map((b) => b.title)).toEqual(["Night Ferry", "Ember Season"]);
  });

  it("is nothing extra for an ordinary invite", async () => {
    await startRound();
    const [plain] = await db.as(owner, (q) => q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]));
    expect(await preview(null, plain.code)).toMatchObject({ club_name: "The Night Owls", showing: null });
  });

  it("wears the viewer's own cover in a vote, and counts past the twelve it lists", async () => {
    const round = await startRound();
    await nominate(owner, round, books[0]);
    await db.as(member, async (q) => {
      await q("insert into public.user_books (book_id, status) values ($1, 'reading') on conflict do nothing", [books[0]]);
      await q("select public.set_my_book_cover($1, 'https://covers.openlibrary.org/b/id/7-L.jpg')", [books[0]]);
    });
    expect((await seen(member))!.books[0].cover_url).toBe("https://covers.openlibrary.org/b/id/7-L.jpg");
    expect((await seen(owner))!.books[0].cover_url).toBe("https://covers.openlibrary.org/b/id/1-L.jpg");

    await db.admin("alter table public.round_nominations disable trigger user");
    await db.admin("with b as (insert into public.books (title) select 'More ' || i from generate_series(1, 14) i returning id) insert into public.round_nominations (round_id, book_id) select $1, id from b", [round]);
    await db.admin("alter table public.round_nominations enable trigger user");
    const all = await seen(owner);
    expect(all!.total).toBe(15);
    expect(all!.books).toHaveLength(12);
  });
});
