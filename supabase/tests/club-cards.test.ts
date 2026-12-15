import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;
let emptyClubId: string;
let clubBookId: string;
let bookId: string;
const shelf: Record<string, string> = {};
const comments: Record<string, string> = {};

async function setProgress(user: string, percent: number) {
  await db.as(user, (q) => q("update public.user_books set progress_percent = $2 where id = $1", [shelf[user], percent]));
}

async function post(user: string, key: string, anchor: number) {
  comments[key] = await db.as(user, async (q) =>
    (
      await q<{ id: string }>("insert into public.comments (club_book_id, body, anchor_percent) values ($1, $2, $3) returning id", [
        clubBookId,
        `About ${key}`,
        anchor,
      ])
    )[0].id,
  );
}

interface Card {
  club_id: string;
  club_book_id: string | null;
  book_title: string | null;
  my_percent: string | null;
  average_percent: string | null;
  readers: number;
  new_comments: number;
  meeting_title: string | null;
  round_status: string | null;
  nominations: number;
}

const cards = (user: string) => db.as(user, (q) => q<Card>("select * from public.club_cards()"));
const card = async (user: string, club = clubId) => (await cards(user)).find((c) => c.club_id === club)!;
const visit = (user: string) =>
  db.as(user, async (q) => (await q<{ new_since: Date | null; unlocked_from: string | null }>("select * from public.visit_discussion($1)", [clubBookId]))[0]);
/** Pretend the last visit was a while ago, so the next one starts a new sitting. */
const ageVisit = (user: string) =>
  db.admin("update public.discussion_visits set seen_at = seen_at - interval '1 hour' where user_id = $1 and club_book_id = $2", [user, clubBookId]);

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("cards-owner@example.com");
  ana = await db.createUser("cards-ana@example.com");
  ben = await db.createUser("cards-ben@example.com");
  outsider = await db.createUser("cards-out@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Night Owls') as id"))[0].id);
  emptyClubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Sisters Read') as id"))[0].id);
  const [{ code }] = await db.as(owner, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
  );
  for (const u of [ana, ben]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
  bookId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.upsert_book('The Way of Kings') as id"))[0].id);
  clubBookId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [clubId, bookId]))[0].id,
  );
  for (const u of [owner, ana]) {
    shelf[u] = await db.as(u, async (q) =>
      (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]))[0].id,
    );
  }
  await setProgress(owner, 60);
  await setProgress(ana, 20);
});

afterAll(async () => {
  await db?.close();
});

/** The club page's per-book "N new" counts. */
const pageCounts = (user: string) =>
  db.as(user, async (q) =>
    Object.fromEntries(
      (await q<{ club_book_id: string; new_comments: number }>("select * from public.club_discussion_new($1)", [clubId])).map((r) => [
        r.club_book_id,
        r.new_comments,
      ]),
    ),
  );

describe("club_cards", () => {
  it("gives one row per club you are in, and none to outsiders", async () => {
    expect((await cards(owner)).map((c) => c.club_id).sort()).toEqual([clubId, emptyClubId].sort());
    expect((await cards(ana)).map((c) => c.club_id)).toEqual([clubId]);
    expect(await cards(outsider)).toEqual([]);
  });

  it("shows the current read, your place and the club's", async () => {
    const mine = await card(ana);
    expect(mine.book_title).toBe("The Way of Kings");
    expect(Number(mine.my_percent)).toBe(20);
    expect(Number(mine.average_percent)).toBe(40);
    expect(mine.readers).toBe(2);
    // Ben hasn't added the book: no place of his own, but he still sees the club's.
    const bens = await card(ben);
    expect(bens.my_percent).toBeNull();
    expect(bens.readers).toBe(2);
  });

  it("has no book, meeting or vote for a club that has none", async () => {
    const empty = await card(owner, emptyClubId);
    expect(empty.club_book_id).toBeNull();
    expect(empty.average_percent).toBeNull();
    expect(empty.meeting_title).toBeNull();
    expect(empty.round_status).toBeNull();
    expect(empty.new_comments).toBe(0);
  });

  it("shows the next meeting and an open vote", async () => {
    await db.as(owner, (q) =>
      q("insert into public.meetings (club_id, title, starts_at, timezone) values ($1, 'Last month', now() - interval '30 days', 'UTC'), ($1, 'Part two', now() + interval '3 days', 'America/New_York')", [
        emptyClubId,
      ]),
    );
    const roundId = await db.as(owner, async (q) =>
      (await q<{ id: string }>("insert into public.book_rounds (club_id, title) values ($1, 'Next read') returning id", [emptyClubId]))[0].id,
    );
    await db.as(owner, (q) => q("insert into public.round_nominations (round_id, book_id) values ($1, $2)", [roundId, bookId]));
    const empty = await card(owner, emptyClubId);
    expect(empty.meeting_title).toBe("Part two");
    expect(empty.round_status).toBe("nominating");
    expect(empty.nominations).toBe(1);
  });

  it("counts comments you can read and haven't seen, never ones ahead of you", async () => {
    await post(owner, "early", 10);
    await post(owner, "late", 50);
    // Ana is at 20%: she can read the early one only.
    expect((await card(ana)).new_comments).toBe(1);
    // Your own comments are never new to you.
    expect((await card(owner)).new_comments).toBe(0);
  });

  it("clears when you open the discussion, and counts what your reading unlocks", async () => {
    const first = await visit(ana);
    // First time in: new is everything since she joined.
    expect(first.new_since).not.toBeNull();
    expect(first.unlocked_from).toBeNull();
    expect((await card(ana)).new_comments).toBe(0);
    // Reloading during that first sitting keeps the same markers.
    const reload = await visit(ana);
    expect(reload.new_since?.getTime()).toBe(first.new_since?.getTime());
    expect(reload.unlocked_from).toBeNull();

    // She reads past the later comment: it is new to her although it was posted before her visit.
    await setProgress(ana, 55);
    expect((await card(ana)).new_comments).toBe(1);

    await ageVisit(ana);
    const second = await visit(ana);
    expect(Number(second.unlocked_from)).toBe(20);
    expect((await card(ana)).new_comments).toBe(0);

    // Opening it again in the same sitting keeps the same markers.
    const again = await visit(ana);
    expect(Number(again.unlocked_from)).toBe(20);
    expect(again.new_since?.getTime()).toBe(second.new_since?.getTime());
  });

  it("tells outsiders nothing", async () => {
    expect(await db.as(outsider, (q) => q("select * from public.visit_discussion($1)", [clubBookId]))).toEqual([]);
    expect(await db.as(outsider, (q) => q("select * from public.discussion_visits"))).toEqual([]);
    // Visits can't be written directly.
    await expect(
      db.as(ana, (q) => q("update public.discussion_visits set seen_at = now() - interval '1 year' where user_id = $1", [ana])),
    ).rejects.toThrow(/permission denied/);
  });
});

describe("comment reactions", () => {
  const react = (user: string, key: string, kind = "love") =>
    db.as(user, (q) => q("insert into public.comment_reactions (comment_id, kind) values ($1, $2)", [comments[key], kind]));
  const visible = (user: string) =>
    db.as(user, (q) => q<{ comment_id: string; kind: string; user_id: string }>("select comment_id, kind, user_id from public.comment_reactions order by created_at"));

  it("lets a member react to a comment they can see, once per kind", async () => {
    await react(ana, "early");
    await react(ana, "early", "laugh");
    await expect(react(ana, "early")).rejects.toThrow(/duplicate key/);
    await expect(react(ana, "early", "applause")).rejects.toThrow(/comment_reactions_kind/);
    expect((await visible(owner)).map((r) => r.kind).sort()).toEqual(["laugh", "love"]);
  });

  it("hides reactions on comments ahead of the reader, and refuses new ones there", async () => {
    await post(owner, "ending", 95);
    await react(owner, "ending", "wow");
    // Ana (55%) can't see the 95% comment, so she can't see or add a reaction to it.
    expect((await visible(ana)).some((r) => r.comment_id === comments.ending)).toBe(false);
    await expect(react(ana, "ending")).rejects.toThrow(/row-level security/);
    // Ben hasn't started the book: he sees nothing past the start.
    expect(await visible(ben)).toEqual([]);
    expect(await visible(outsider)).toEqual([]);
  });

  it("only lets you react as yourself and remove your own", async () => {
    await expect(
      db.as(ana, (q) => q("insert into public.comment_reactions (comment_id, user_id, kind) values ($1, $2, 'same')", [comments.early, owner])),
    ).rejects.toThrow(/row-level security/);
    await db.as(owner, (q) => q("delete from public.comment_reactions where comment_id = $1", [comments.early]));
    expect((await visible(owner)).filter((r) => r.comment_id === comments.early)).toHaveLength(2);
    await db.as(ana, (q) => q("delete from public.comment_reactions where comment_id = $1 and kind = 'laugh'", [comments.early]));
    expect((await visible(owner)).filter((r) => r.comment_id === comments.early).map((r) => r.kind)).toEqual(["love"]);
  });

  it("hides reactions across a block", async () => {
    await db.as(owner, (q) => q("insert into public.blocks (blocked_id) values ($1)", [ana]));
    expect((await visible(owner)).filter((r) => r.user_id === ana)).toEqual([]);
    await db.as(owner, (q) => q("delete from public.blocks where blocked_id = $1", [ana]));
  });
});

describe("club_discussion_new", () => {
  it("matches the club card's count for the current book", async () => {
    for (const u of [owner, ana, ben]) {
      const n = (await card(u)).new_comments;
      expect((await pageCounts(u))[clubBookId] ?? 0).toBe(n);
    }
  });

  it("clears when the discussion is opened, like the card", async () => {
    await post(owner, "page-count", 1);
    expect((await pageCounts(ana))[clubBookId]).toBe((await card(ana)).new_comments);
    expect((await card(ana)).new_comments).toBeGreaterThan(0);
    await ageVisit(ana);
    await visit(ana);
    expect((await pageCounts(ana))[clubBookId]).toBeUndefined();
    expect((await card(ana)).new_comments).toBe(0);
  });

  it("gives nothing to someone outside the club", async () => {
    expect(await pageCounts(outsider)).toEqual({});
  });
});
