import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ahead: string; // a member who has read to 80%
let behind: string; // a member at 10%
let joiner: string;
let stranger: string;
let clubId: string;
let bookId: string;
let clubBookId: string;
let inviteCode: string;

interface Row {
  id: string;
  kind: string;
  user_id: string;
  data: Record<string, unknown>;
  read_at: string | null;
  delivered_at: string | null;
}

const mine = (user: string, kind?: string) =>
  db.as(user, (q) =>
    q<Row>(`select * from public.notifications ${kind ? "where kind = $1" : ""} order by updated_at`, kind ? [kind] : []),
  );

async function shelve(user: string, percent: number) {
  await db.as(user, async (q) => {
    const [ub] = await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]);
    await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', $2)", [ub.id, percent]);
  });
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("n-owner@example.com", { full_name: "Olive Owner" });
  ahead = await db.createUser("n-ahead@example.com", { full_name: "Ada Ahead" });
  behind = await db.createUser("n-behind@example.com", { full_name: "Bo Behind" });
  joiner = await db.createUser("n-joiner@example.com", { full_name: "Jo Joiner" });
  stranger = await db.createUser("n-stranger@example.com");

  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Night Owls', null) as id"))[0].id);
  inviteCode = await db.as(owner, async (q) => (await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]))[0].code);
  await db.as(ahead, (q) => q("select public.redeem_club_invite($1)", [inviteCode]));
  await db.as(behind, (q) => q("select public.redeem_club_invite($1)", [inviteCode]));

  bookId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("select public.upsert_book('Piranesi', '{Susanna Clarke}') as id"))[0].id,
  );
  clubBookId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [clubId, bookId]))[0].id,
  );
  await shelve(owner, 100);
  await shelve(ahead, 80);
  await shelve(behind, 10);
});

afterAll(async () => {
  await db?.close();
});

describe("club activity", () => {
  it("tells the owner who joined, folded into one notification", async () => {
    const joined = await mine(owner, "member_joined");
    expect(joined).toHaveLength(1);
    expect(joined[0].data.count).toBe(2);
    expect(joined[0].data.club_name).toBe("Night Owls");
    // Members don't hear about each other joining.
    expect(await mine(ahead, "member_joined")).toHaveLength(0);
  });

  it("tells members about a new club read, but not whoever added it", async () => {
    expect((await mine(ahead, "club_read"))[0].data.book_title).toBe("Piranesi");
    expect(await mine(owner, "club_read")).toHaveLength(0);
  });
});

describe("discussion", () => {
  let commentId: string;

  it("only notifies members who can already read the comment", async () => {
    commentId = await db.as(owner, async (q) =>
      (await q<{ id: string }>("insert into public.comments (club_book_id, body, anchor_percent) values ($1, 'The Other is lying!', 60) returning id", [clubBookId]))[0].id,
    );
    const seen = await mine(ahead, "discussion");
    expect(seen).toHaveLength(1);
    expect(seen[0].data.snippet).toBe("The Other is lying!");
    // Behind the anchor: nothing at all, not even a hint.
    expect(await mine(behind)).toEqual((await mine(behind)).filter((n) => n.kind !== "discussion"));
    expect(await mine(behind, "discussion")).toHaveLength(0);
    // Never yourself.
    expect(await mine(owner, "discussion")).toHaveLength(0);
  });

  it("folds more posts into the same unread notification, and is only delivered once", async () => {
    await db.admin("update public.notifications set delivered_at = now()");
    await db.as(owner, (q) => q("insert into public.comments (club_book_id, body, anchor_percent) values ($1, 'Early thoughts', 5)", [clubBookId]));
    const seen = await mine(ahead, "discussion");
    expect(seen).toHaveLength(1);
    expect(seen[0].data.count).toBe(2);
    expect(seen[0].data.snippet).toBe("Early thoughts");
    expect(seen[0].delivered_at).not.toBeNull();
    // The member behind sees the early one.
    expect(await mine(behind, "discussion")).toHaveLength(1);
  });

  it("sends a reply to the person replied to, when they can read it", async () => {
    await db.as(ahead, (q) =>
      q("insert into public.comments (club_book_id, parent_id, body, anchor_percent) values ($1, $2, 'Agreed', 0)", [clubBookId, commentId]),
    );
    const replies = await mine(owner, "reply");
    expect(replies).toHaveLength(1);
    expect(replies[0].data.actor_name).toBe("Ada Ahead");
    // The reply inherits the 60% anchor, so the member at 10% still hears nothing about it.
    expect((await mine(behind, "discussion"))[0].data.count).toBe(1);
  });

  it("drops the words of a deleted comment", async () => {
    const [reply] = await db.as(owner, (q) => q<{ id: string }>("select id from public.comments where body = 'Agreed'"));
    await db.as(ahead, (q) => q("update public.comments set deleted_at = now() where id = $1", [reply.id]));
    expect(await mine(owner, "reply")).toHaveLength(0);
  });
});

describe("reading and marking", () => {
  it("is private to its recipient", async () => {
    const [n] = await mine(ahead);
    expect(await db.as(stranger, (q) => q("select * from public.notifications where id = $1", [n.id]))).toHaveLength(0);
    await db.as(stranger, (q) => q("update public.notifications set read_at = now() where id = $1", [n.id]));
    expect((await mine(ahead)).find((r) => r.id === n.id)?.read_at).toBeNull();
  });

  it("can't be written or rewritten by clients", async () => {
    await expect(
      db.as(stranger, (q) => q("insert into public.notifications (user_id, kind) values ($1, 'cheer')", [stranger])),
    ).rejects.toThrow();
    const [n] = await mine(ahead);
    await expect(db.as(ahead, (q) => q("update public.notifications set data = '{}' where id = $1", [n.id]))).rejects.toThrow();
  });

  it("counts unread per club and marks a discussion read", async () => {
    const [badges] = await db.as(ahead, (q) => q<{ b: { unread: number; clubs: Record<string, number> } }>("select public.notification_badges() as b"));
    expect(badges.b.unread).toBeGreaterThan(0);
    expect(badges.b.clubs[clubId]).toBe(badges.b.unread);

    await db.as(ahead, (q) => q("select public.mark_notifications_read_for(null, $1)", [clubBookId]));
    expect((await mine(ahead, "discussion"))[0].read_at).not.toBeNull();
    // A new post after reading starts a fresh notification.
    await db.as(owner, (q) => q("insert into public.comments (club_book_id, body, anchor_percent) values ($1, 'Halls!', 20)", [clubBookId]));
    expect(await mine(ahead, "discussion")).toHaveLength(2);

    const [left] = await db.as(ahead, (q) => q<{ n: number }>("select public.mark_notifications_read() as n"));
    expect(left.n).toBe(0);
  });
});

describe("meetings", () => {
  let meetingId: string;

  it("tells members about new and moved meetings", async () => {
    meetingId = await db.as(owner, async (q) =>
      (await q<{ id: string }>("insert into public.meetings (club_id, title, starts_at, timezone) values ($1, 'Wrap-up', now() + interval '3 days', 'America/New_York') returning id", [clubId]))[0].id,
    );
    const [n] = await mine(ahead, "meeting_new");
    expect(n.data.title).toBe("Wrap-up");
    expect(n.data.timezone).toBe("America/New_York");
    await db.as(owner, (q) => q("update public.meetings set notes = 'bring snacks' where id = $1", [meetingId]));
    expect(await mine(ahead, "meeting_changed")).toHaveLength(0);
    await db.as(owner, (q) => q("update public.meetings set starts_at = now() + interval '20 hours' where id = $1", [meetingId]));
    expect(await mine(ahead, "meeting_changed")).toHaveLength(1);
  });

  it("reminds people once, skipping those who can't come", async () => {
    await db.as(behind, (q) => q("insert into public.meeting_rsvps (meeting_id, response) values ($1, 'not_going')", [meetingId]));
    await expect(db.as(ahead, (q) => q("select public.queue_meeting_reminders()"))).rejects.toThrow();
    const [first] = await db.admin<{ n: number }>("select public.queue_meeting_reminders() as n");
    expect(first.n).toBe(2);
    const [again] = await db.admin<{ n: number }>("select public.queue_meeting_reminders() as n");
    expect(again.n).toBe(0);
    expect(await mine(ahead, "meeting_reminder")).toHaveLength(1);
    expect(await mine(behind, "meeting_reminder")).toHaveLength(0);
  });

  it("says when an upcoming meeting is cancelled", async () => {
    await db.as(owner, (q) => q("delete from public.meetings where id = $1", [meetingId]));
    expect((await mine(ahead, "meeting_cancelled"))[0].data.title).toBe("Wrap-up");
  });
});

describe("friends and cheers", () => {
  let friendshipId: string;

  it("sends a request, and replaces it with an acceptance", async () => {
    friendshipId = await db.as(joiner, async (q) =>
      (await q<{ id: string }>("insert into public.friendships (addressee_id) values ($1) returning id", [ahead]))[0].id,
    );
    expect((await mine(ahead, "friend_request"))[0].data.actor_name).toBe("Jo Joiner");
    await db.as(ahead, (q) => q("update public.friendships set status = 'accepted' where id = $1", [friendshipId]));
    expect(await mine(joiner, "friend_accepted")).toHaveLength(1);
    expect((await mine(ahead, "friend_request"))[0].read_at).not.toBeNull();
  });

  it("removes a request that was withdrawn", async () => {
    const id = await db.as(stranger, async (q) =>
      (await q<{ id: string }>("insert into public.friendships (addressee_id) values ($1) returning id", [behind]))[0].id,
    );
    expect(await mine(behind, "friend_request")).toHaveLength(1);
    await db.as(stranger, (q) => q("delete from public.friendships where id = $1", [id]));
    expect(await mine(behind, "friend_request")).toHaveLength(0);
  });

  it("doesn't notify across a block", async () => {
    await db.as(owner, (q) => q("insert into public.blocks (blocked_id) values ($1)", [behind]));
    await db.as(behind, (q) => q("insert into public.comments (club_book_id, body, anchor_percent) values ($1, 'Hello', 0)", [clubBookId]));
    const ownerDiscussion = await mine(owner, "discussion");
    expect(ownerDiscussion.every((n) => n.data.actor_name !== "Bo Behind")).toBe(true);
  });

  it("folds cheers together", async () => {
    const [event] = await db.admin<{ id: string }>("select id from public.progress_events where user_id = $1", [ahead]);
    await db.as(joiner, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'clap')", [event.id]));
    await db.as(joiner, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'fire')", [event.id]));
    const cheers = await mine(ahead, "cheer");
    expect(cheers).toHaveLength(1);
    expect(cheers[0].data.count).toBe(2);
    expect(cheers[0].data.book_title).toBe("Piranesi");
  });
});

describe("delivery", () => {
  it("lets only the service role claim deliveries, once", async () => {
    await expect(db.as(ahead, (q) => q("select * from public.claim_notification_deliveries(10)"))).rejects.toThrow();
    const claimed = await db.admin<{ notification: Row; email: string; unread: number }>("select * from public.claim_notification_deliveries(500)");
    expect(claimed.length).toBeGreaterThan(0);
    expect(claimed.every((c) => c.email.endsWith("@example.com"))).toBe(true);
    expect(await db.admin("select * from public.claim_notification_deliveries(500)")).toHaveLength(0);
  });

  it("moves a phone's token to whoever signs in on it", async () => {
    const token = "ab".repeat(32);
    await db.as(ahead, (q) => q("select public.register_push_device($1, 'sandbox', '1.0')", [token]));
    await db.as(behind, (q) => q("select public.register_push_device($1)", [token.toUpperCase()]));
    expect(await db.as(ahead, (q) => q("select * from public.push_devices"))).toHaveLength(0);
    const [row] = await db.as(behind, (q) => q<{ environment: string }>("select * from public.push_devices"));
    expect(row.environment).toBe("production");
    await expect(db.as(stranger, (q) => q("insert into public.push_devices (token, user_id) values ($1, $2)", ["cd".repeat(32), stranger]))).rejects.toThrow();
  });
});

describe("limits on repeats", () => {
  it("notifies about the same person's friend request at most 3 times a day", async () => {
    const pester = await db.createUser("pester@example.com");
    const target = await db.createUser("pestered@example.com");
    const seen: number[] = [];
    for (let i = 0; i < 5; i++) {
      const [f] = await db.as(pester, (q) =>
        q<{ id: string }>("insert into public.friendships (addressee_id) values ($1) returning id", [target]),
      );
      seen.push((await mine(target, "friend_request")).length);
      await db.as(pester, (q) => q("delete from public.friendships where id = $1", [f.id]));
    }
    expect(seen).toEqual([1, 1, 1, 0, 0]);
  });

  it("keeps an account to 10 push devices", async () => {
    const phones = await db.createUser("phones@example.com");
    for (let i = 0; i < 12; i++) {
      await db.as(phones, (q) => q("select public.register_push_device($1)", [i.toString(16).padStart(64, "a")]));
    }
    const [row] = await db.admin<{ n: number }>("select count(*)::int as n from public.push_devices where user_id = $1", [phones]);
    expect(row.n).toBe(10);
  });

  it("refuses meetings at impossible times or in unknown zones", async () => {
    const insert = (startsAt: string, zone: string) =>
      db.as(owner, (q) => q("insert into public.meetings (club_id, title, starts_at, timezone) values ($1, 'Bad', $2, $3)", [clubId, startsAt, zone]));
    await expect(insert("infinity", "UTC")).rejects.toThrow();
    await expect(insert("2026-03-01T18:00:00Z", "Mars/Olympus")).rejects.toThrow(/time zone/);
  });
});
