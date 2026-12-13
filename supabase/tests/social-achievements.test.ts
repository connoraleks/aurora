import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let stranger: string;
let clubId: string;
let bookId: string;
const shelf: Record<string, string> = {};

interface BoardRow {
  key: string;
  value: string;
  levels: number[];
}
interface FeedRow {
  id: string;
  user_id: string;
  key: string;
  cheers: { emoji: string; from_user: string }[];
}

const values = async (user: string) =>
  Object.fromEntries(
    (await db.as(user, (q) => q<BoardRow>("select * from public.achievement_board($1, 'UTC')", [user]))).map((r) => [r.key, r]),
  );
const sync = (user: string) => db.as(user, (q) => q("select * from public.sync_achievements('UTC')"));

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("soc-owner@example.com");
  ana = await db.createUser("soc-ana@example.com");
  ben = await db.createUser("soc-ben@example.com");
  stranger = await db.createUser("soc-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted')", [
    owner,
    ana,
    ben,
  ]);

  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Socials') as id"))[0].id);
  // Ana joins through the owner's invite.
  const [{ code }] = await db.as(owner, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
  );
  await db.as(ana, (q) => q("select public.redeem_club_invite($1)", [code]));

  bookId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.upsert_book('Circe', '{}', null, null, 2018, 400) as id"))[0].id);
  for (const u of [owner, ana, ben]) {
    shelf[u] = await db.as(u, async (q) =>
      (await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'ebook') returning id", [bookId]))[0].id,
    );
  }
  const [{ id: clubBookId }] = await db.as(owner, (q) =>
    q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [clubId, bookId]),
  );
  // A meeting last week. Ana finished two days before it and said she was going.
  const [{ id: meetingId }] = await db.as(owner, (q) =>
    q<{ id: string }>(
      "insert into public.meetings (club_id, club_book_id, title, starts_at, timezone) values ($1, $2, 'Circe night', now() - interval '7 days', 'UTC') returning id",
      [clubId, clubBookId],
    ),
  );
  await db.as(ana, (q) =>
    q("insert into public.progress_events (user_book_id, format, percent, created_at) values ($1, 'ebook', 100, now() - interval '9 days')", [shelf[ana]]),
  );
  await db.as(ana, (q) => q("insert into public.meeting_rsvps (meeting_id, response) values ($1, 'going')", [meetingId]));
  // Ben (the owner's friend, not in the club) finishes the same book a few days later.
  await db.as(ben, (q) =>
    q("insert into public.progress_events (user_book_id, format, percent, created_at) values ($1, 'audiobook', 100, now() - interval '5 days')", [shelf[ben]]),
  );
  await db.admin("update public.user_books set finished_on = (now() - interval '9 days')::date where id = $1", [shelf[ana]]);
  await db.admin("update public.user_books set finished_on = (now() - interval '5 days')::date where id = $1", [shelf[ben]]);
});

afterAll(async () => {
  await db?.close();
});

describe("friends and clubs achievements", () => {
  it("counts finishing the club read before the meeting, in any format", async () => {
    const v = await values(ana);
    expect(Number(v.ready_for_book_club.value)).toBe(1);
    expect(Number(v.perfect_attendance.value)).toBe(1);
    expect((await values(owner)).ready_for_book_club?.value).toBe("0");
  });

  it("credits the inviter once the new member shelves a book", async () => {
    expect(Number((await values(owner)).recruiter.value)).toBe(1);
  });

  it("finds buddy reads only between friends", async () => {
    // Ana and Ben finished four days apart but aren't friends.
    expect(Number((await values(ana)).buddy_read.value)).toBe(0);
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [ana, ben]);
    expect(Number((await values(ana)).buddy_read.value)).toBe(1);
  });

  it("shows new achievements in friends' feeds and lets them be cheered, but not the backfill", async () => {
    await sync(ana); // first sync: backfill
    const backfill = await db.as(owner, (q) => q<FeedRow>("select * from public.achievement_feed($1)", [[ana]]));
    expect(backfill).toHaveLength(0);

    // Ana's new cheer-giving earns nothing yet; mark the next level as fresh by earning Critic.
    await db.as(ana, (q) => q("update public.user_books set review = 'Loved it' where id = $1", [shelf[ana]]));
    await sync(ana);
    const feed = await db.as(owner, (q) => q<FeedRow>("select * from public.achievement_feed($1)", [[ana]]));
    expect(feed.map((f) => f.key)).toContain("critic");

    const critic = feed.find((f) => f.key === "critic")!;
    await db.as(owner, (q) => q("insert into public.cheers (user_achievement_id, emoji) values ($1, 'party')", [critic.id]));
    const [again] = await db.as(owner, (q) => q<FeedRow>("select * from public.achievement_feed($1)", [[ana]]));
    expect(again.cheers).toEqual([{ emoji: "party", from_user: owner }]);
    const [note] = await db.admin<{ data: { achievement_key: string } }>(
      "select data from public.notifications where user_id = $1 and kind = 'cheer'",
      [ana],
    );
    expect(note.data.achievement_key).toBe("critic");
    expect(Number((await values(ana)).crowd_favourite.value)).toBe(1);
    expect(Number((await values(owner)).cheerleader.value)).toBe(1);
  });

  it("refuses cheers on backfilled achievements and from people who can't see you", async () => {
    const [backfilled] = await db.admin<{ id: string }>("select id from public.user_achievements where user_id = $1 and backfilled limit 1", [ana]);
    await expect(
      db.as(owner, (q) => q("insert into public.cheers (user_achievement_id, emoji) values ($1, 'clap')", [backfilled.id])),
    ).rejects.toThrow();
    const [fresh] = await db.admin<{ id: string }>("select id from public.user_achievements where user_id = $1 and not backfilled limit 1", [ana]);
    await expect(
      db.as(stranger, (q) => q("insert into public.cheers (user_achievement_id, emoji) values ($1, 'clap')", [fresh.id])),
    ).rejects.toThrow();
    expect(await db.as(stranger, (q) => q("select * from public.achievement_feed($1)", [[ana]]))).toHaveLength(0);
  });

  it("still counts cheers on progress", async () => {
    const [{ id }] = await db.admin<{ id: string }>("select id from public.progress_events where user_id = $1 limit 1", [ben]);
    await db.as(owner, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'fire')", [id]));
    expect(Number((await values(owner)).cheerleader.value)).toBe(2);
  });
});
