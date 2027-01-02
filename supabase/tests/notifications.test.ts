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

describe("a new club owner", () => {
  // Their own people, so the unread counts the other tests check stay as they are.
  let ana: string;
  let ben: string;
  let cat: string;
  beforeAll(async () => {
    ana = await db.createUser("n-ana@example.com", { full_name: "Ana Owl" });
    ben = await db.createUser("n-ben@example.com", { full_name: "Ben Owl" });
    cat = await db.createUser("n-cat@example.com", { full_name: "Cat Owl" });
  });

  const notes = (user: string, club: string) => mine(user, "club_owner").then((rows) => rows.filter((r) => r.data.club_name === club));

  async function clubOf(user: string, name: string, joining: string[]) {
    const [club] = await db.as(user, (q) => q<{ id: string }>("select public.create_club($1, null) as id", [name]));
    const [invite] = await db.as(user, (q) => q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [club.id]));
    for (const u of joining) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [invite.code]));
    return club.id;
  }
  const handOver = (from: string, club: string, to: string) =>
    db.as(from, (q) => q("select public.transfer_club_ownership($1, $2)", [club, to]));

  it("hears who handed them the club, and nobody else does", async () => {
    const club = await clubOf(ana, "Handed Over", [ben, cat]);
    await handOver(ana, club, ben);
    const [note, ...rest] = await notes(ben, "Handed Over");
    expect(rest).toHaveLength(0);
    expect(note.data.actor_name).toBe("Ana Owl");
    expect(note.read_at).toBeNull();
    expect(await notes(ana, "Handed Over")).toHaveLength(0);
    expect(await notes(cat, "Handed Over")).toHaveLength(0);
  });

  it("loses the unread note when the club moves on before they saw it", async () => {
    const club = await clubOf(ana, "Moved On", [ben, cat]);
    await handOver(ana, club, ben);
    await handOver(ben, club, cat);
    expect(await notes(ben, "Moved On")).toHaveLength(0);
    expect((await notes(cat, "Moved On"))[0].data.actor_name).toBe("Ben Owl");
  });

  it("isn't told when the handover is refused, or to themselves", async () => {
    const club = await clubOf(ana, "Kept", [ben]);
    await expect(handOver(ben, club, ben)).rejects.toThrow(/only the owner/);
    await expect(handOver(ana, club, stranger)).rejects.toThrow(/must be a member/);
    await handOver(ana, club, ana);
    for (const u of [ana, ben]) expect(await notes(u, "Kept")).toHaveLength(0);
  });

  it("hears about a club they inherit from someone who deleted their account", async () => {
    const leaving = await db.createUser("n-leaving@example.com", { full_name: "Lee Leaving" });
    await clubOf(leaving, "Inherited", [ben]);
    await db.as(leaving, (q) => q("select public.delete_my_account()"));
    const [note] = await notes(ben, "Inherited");
    expect(note.data.actor_name).toBeUndefined();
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
    // Members were told about the move a moment ago: no reminder on top of that yet.
    const [early] = await db.admin<{ n: number }>("select public.queue_meeting_reminders() as n");
    expect(early.n).toBe(0);
    expect(await mine(ahead, "meeting_reminder")).toHaveLength(0);
    // Six hours on.
    await db.admin("update public.meetings set announced_at = now() - interval '6 hours 1 minute' where id = $1", [meetingId]);
    const [first] = await db.admin<{ n: number }>("select public.queue_meeting_reminders() as n");
    expect(first.n).toBe(2);
    const [again] = await db.admin<{ n: number }>("select public.queue_meeting_reminders() as n");
    expect(again.n).toBe(0);
    expect(await mine(ahead, "meeting_reminder")).toHaveLength(1);
    expect(await mine(behind, "meeting_reminder")).toHaveLength(0);
  });

  it("doesn't follow a meeting made for tonight with a reminder straight away", async () => {
    const tonight = await db.as(owner, async (q) =>
      (await q<{ id: string }>("insert into public.meetings (club_id, title, starts_at, timezone) values ($1, 'Tonight', now() + interval '8 hours', 'UTC') returning id", [clubId]))[0].id,
    );
    const reminders = () =>
      db.admin<{ user_id: string }>("select user_id from public.notifications where kind = 'meeting_reminder' and subject_id = $1", [tonight]);
    expect((await mine(ahead, "meeting_new")).some((n) => n.data.title === "Tonight")).toBe(true);
    await db.admin("select public.queue_meeting_reminders()");
    expect(await reminders()).toHaveLength(0);

    // Whoever runs the club can't backdate the notice to get a second one out early.
    await db.as(owner, (q) => q("update public.meetings set announced_at = now() - interval '1 day', notes = 'rooftop' where id = $1", [tonight]));
    await db.admin("select public.queue_meeting_reminders()");
    expect(await reminders()).toHaveLength(0);

    // Six hours later, two hours before it starts, the reminder goes out, once.
    await db.admin("update public.meetings set announced_at = now() - interval '6 hours 1 minute' where id = $1", [tonight]);
    await db.admin("select public.queue_meeting_reminders()");
    expect(await reminders()).toHaveLength(3);
    await db.admin("select public.queue_meeting_reminders()");
    expect(await reminders()).toHaveLength(3);
    await db.as(owner, (q) => q("delete from public.meetings where id = $1", [tonight]));
  });

  it("says when an upcoming meeting is cancelled", async () => {
    await db.as(owner, (q) => q("delete from public.meetings where id = $1", [meetingId]));
    expect((await mine(ahead, "meeting_cancelled")).some((n) => n.data.title === "Wrap-up")).toBe(true);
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

  it("offers a failed push or email again, later, with only what is still owed", async () => {
    type Claim = { notification: Row; retry: { attempts: number; email: boolean; push: string[] } | null };
    const claim = () => db.asServer((q) => q<Claim>("select * from public.claim_notification_deliveries(500)"));
    const handBack = (items: unknown[]) =>
      db.asServer(async (q) => (await q<{ n: number }>("select public.retry_notification_deliveries($1::jsonb) as n", [JSON.stringify(items)]))[0].n);
    const due = (id: string) => db.admin("update app.notification_retries set retry_at = now() - interval '1 second' where notification_id = $1", [id]);

    const asker = await db.createUser("n-asker@example.com");
    await db.as(asker, (q) => q("insert into public.friendships (addressee_id) values ($1)", [ahead]));
    const [first] = await claim();
    expect(first.notification.kind).toBe("friend_request");
    expect(first.retry).toBeNull();
    const id = first.notification.id;
    const token = "ef".repeat(32);

    // Readers can't hand anything back, nor see what is waiting.
    await expect(db.as(ahead, (q) => q("select public.retry_notification_deliveries($1::jsonb)", [JSON.stringify([{ id, email: true }])]))).rejects.toThrow();
    await expect(db.as(ahead, (q) => q("select * from app.notification_retries"))).rejects.toThrow();

    // Nothing owed, or a notification that doesn't exist: nothing is queued.
    expect(await handBack([{ id, email: false, push: [] }, { id: "00000000-0000-0000-0000-000000000000", email: true }])).toBe(0);

    // The push to one phone failed. Not offered again until five minutes have passed.
    expect(await handBack([{ id, email: false, push: [token] }])).toBe(1);
    expect(await claim()).toHaveLength(0);
    const [wait] = await db.admin<{ minutes: number }>(
      "select round(extract(epoch from retry_at - now()) / 60)::int as minutes from app.notification_retries where notification_id = $1", [id]);
    expect(wait.minutes).toBe(5);
    await due(id);
    const [second] = await claim();
    expect(second.notification.id).toBe(id);
    expect(second.retry).toEqual({ attempts: 1, email: false, push: [token] });
    expect(await claim()).toHaveLength(0);

    // Fails again, and again: 30 minutes, then 3 hours.
    expect(await handBack([{ id, email: false, push: [token] }])).toBe(1);
    await due(id);
    expect((await claim())[0].retry?.attempts).toBe(2);
    expect(await handBack([{ id, email: true, push: [] }])).toBe(1);
    await due(id);
    expect((await claim())[0].retry).toEqual({ attempts: 3, email: true, push: [] });

    // The fourth failure is the last: it is left alone.
    expect(await handBack([{ id, email: true, push: [] }])).toBe(0);
    await due(id);
    expect(await claim()).toHaveLength(0);
    const [row] = await db.admin<{ delivered_at: string | null }>("select delivered_at from public.notifications where id = $1", [id]);
    expect(row.delivered_at).not.toBeNull();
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

  describe("an Android phone", () => {
    const address = "dQw4w9WgXcQ_Az-09:Zz";
    const phones = (who: string) => db.as(who, (q) => q<{ token: string; platform: string; environment: string }>("select token, platform, environment from public.push_devices order by token"));
    const register = (who: string, token: string, platform = "android") =>
      db.as(who, (q) => q("select public.register_push_device(p_token => $1, p_app_version => '0.1 (1)', p_platform => $2)", [token, platform]));
    const leave = (who: string, token: string) => db.as(who, (q) => q("select public.unregister_push_device($1)", [token]));

    it("keeps its address as it is, and moves with whoever signs in", async () => {
      const one = await db.createUser("android-one@example.com");
      const two = await db.createUser("android-two@example.com");
      await register(one, address);
      await register(one, address);
      expect(await phones(one)).toEqual([{ token: address, platform: "android", environment: "production" }]);
      await register(two, address);
      expect(await phones(one)).toEqual([]);
      // Somebody else can't take it off, and another way of writing it is another phone's.
      await leave(one, address);
      await leave(two, address.toLowerCase());
      expect(await phones(two)).toHaveLength(1);
      await leave(two, address);
      expect(await phones(two)).toEqual([]);
    });

    it("is refused with an address or a name that can't be one", async () => {
      const who = await db.createUser("android-odd@example.com");
      for (const odd of ["has a space in it", "a".repeat(15), "a".repeat(2001), "späße".repeat(5), 'aaaaaaaaaaaaaaaa","bbbb', ""]) await expect(register(who, odd), odd).rejects.toThrow();
      for (const platform of ["windows", "", "iOS"]) await expect(register(who, "ab".repeat(32), platform), platform).rejects.toThrow();
      await expect(register(who, address, "ios")).rejects.toThrow();
      await expect(db.as(who, (q) => q("select public.register_push_device(p_token => $1, p_platform => null)", [address]))).rejects.toThrow();
      for (const fits of ["a".repeat(16), "Z".repeat(2000)]) await register(who, fits);
      expect(await phones(who)).toHaveLength(2);
    });

    it("leaves iPhones as they were", async () => {
      const who = await db.createUser("still-iphone@example.com");
      const token = "AB".repeat(32);
      await db.as(who, (q) => q("select public.register_push_device(p_token => $1, p_environment => 'sandbox', p_app_version => '1.3.0 (30)')", [token]));
      expect(await phones(who)).toEqual([{ token: token.toLowerCase(), platform: "ios", environment: "sandbox" }]);
      await leave(who, token);
      expect(await phones(who)).toEqual([]);
    });

    it("counts among the ten an account can have", async () => {
      const who = await db.createUser("many-phones@example.com");
      for (let i = 0; i < 6; i++) await db.as(who, (q) => q("select public.register_push_device($1)", [i.toString(16).padStart(64, "b")]));
      for (let i = 0; i < 6; i++) await register(who, `${address}${i}`);
      const all = await phones(who);
      expect([all.length, all.filter((one) => one.platform === "android").length]).toEqual([10, 6]);
    });

    it("isn't for somebody who isn't signed in", async () => {
      for (const ask of ["register_push_device($1)", "unregister_push_device($1)"]) await expect(db.as(null, (q) => q(`select public.${ask}`, [address])), ask).rejects.toThrow(/permission denied/);
    });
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

describe("edited comments", () => {
  const post = (body: string, anchor: number) =>
    db.as(owner, async (q) =>
      (await q<{ id: string }>("insert into public.comments (club_book_id, body, anchor_percent) values ($1, $2, $3) returning id", [clubBookId, body, anchor]))[0].id,
    );
  const about = (user: string, commentId: string) =>
    db.admin<Row>("select * from public.notifications where user_id = $1 and data ->> 'comment_id' = $2", [user, commentId]);
  const unreadDiscussion = (user: string) =>
    db.admin<Row>("select * from public.notifications where user_id = $1 and kind = 'discussion' and read_at is null", [user]);

  it("gives everyone who can read it the new words", async () => {
    // An earlier test left the owner blocking Bo.
    await db.admin("delete from public.blocks");
    await db.admin("update public.notifications set read_at = now() where read_at is null");
    const id = await post("Teh statues", 5);
    expect((await about(behind, id))[0].data.snippet).toBe("Teh statues");
    await db.as(owner, (q) => q("update public.comments set body = 'The statues' where id = $1", [id]));
    expect((await about(behind, id))[0].data.snippet).toBe("The statues");
    expect((await about(ahead, id))[0].data.snippet).toBe("The statues");
  });

  it("takes a comment moved later in the book away from people who haven't read that far", async () => {
    await db.admin("update public.notifications set read_at = now() where read_at is null");
    // Ada has read to 80%, Bo to 10%.
    const id = await post("Something odd about the tides", 5);
    expect(await about(ahead, id)).toHaveLength(1);
    expect(await about(behind, id)).toHaveLength(1);

    await db.as(owner, (q) => q("update public.comments set body = 'The tides give away who the Other is', anchor_percent = 50 where id = $1", [id]));
    // Ada can still read it, where it is now.
    const [kept] = await about(ahead, id);
    expect(kept.data.snippet).toBe("The tides give away who the Other is");
    expect(kept.data.anchor_percent).toBe(50);
    // Bo can't: his notification was about this comment alone, so it goes.
    expect(await about(behind, id)).toHaveLength(0);
    expect(await unreadDiscussion(behind)).toHaveLength(0);
    expect(JSON.stringify(await mine(behind))).not.toContain("who the Other is");
  });

  it("keeps a folded notification but drops the words nobody there may read yet", async () => {
    await db.admin("update public.notifications set read_at = now() where read_at is null");
    await post("First impressions", 5);
    const id = await post("A small thing", 5);
    expect((await unreadDiscussion(behind))[0].data.count).toBe(2);

    await db.as(owner, (q) => q("update public.comments set body = 'A small thing: the ending is a trick', anchor_percent = 95 where id = $1", [id]));
    for (const user of [ahead, behind]) {
      const [n] = await unreadDiscussion(user);
      expect(n.data.count).toBe(2);
      expect(n.data.snippet).toBeUndefined();
      expect(n.data.comment_id).toBeUndefined();
    }
  });
});
