import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string; // club owner
let admin: string; // promoted to club admin
let member: string; // regular member
let outsider: string; // not in the club
let friend: string; // friends with member, not in club

let clubId: string;
let bookId: string;
let clubBookId: string;

async function expectDenied(p: Promise<unknown>) {
  await expect(p).rejects.toThrow();
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("owner@example.com", { full_name: "Olive Owner" });
  admin = await db.createUser("admin@example.com");
  member = await db.createUser("member@example.com");
  outsider = await db.createUser("outsider@example.com");
  friend = await db.createUser("friend@example.com");

  clubId = await db.as(owner, async (q) => {
    const [row] = await q<{ id: string }>("select public.create_club('Tuesday Readers', 'We read') as id");
    return row.id;
  });

  // Owner invites admin (as admin) and member (as member).
  const [adminInvite, memberInvite] = await db.as(owner, async (q) => {
    const a = await q<{ code: string }>(
      "insert into public.club_invites (club_id, role) values ($1, 'admin') returning code",
      [clubId],
    );
    const m = await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [
      clubId,
    ]);
    return [a[0].code, m[0].code];
  });
  await db.as(admin, (q) => q("select public.redeem_club_invite($1)", [adminInvite]));
  await db.as(member, (q) => q("select public.redeem_club_invite($1)", [memberInvite.toLowerCase()]));

  bookId = await db.as(owner, async (q) => {
    const [row] = await q<{ id: string }>(
      "select public.upsert_book('Piranesi', '{Susanna Clarke}', p_page_count => 272) as id",
    );
    return row.id;
  });
  clubBookId = await db.as(admin, async (q) => {
    const [row] = await q<{ id: string }>(
      "insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id",
      [clubId, bookId],
    );
    return row.id;
  });
});

afterAll(async () => {
  await db?.close();
});

describe("profiles", () => {
  it("are created on sign-up with a clean, unique username", async () => {
    const dupe = await db.createUser("owner@elsewhere.org");
    const rows = await db.admin<{ id: string; username: string; display_name: string }>(
      "select id, username, display_name from public.profiles where id in ($1, $2)",
      [owner, dupe],
    );
    const byId = Object.fromEntries(rows.map((r) => [r.id, r]));
    expect(byId[owner].username).toBe("owner");
    expect(byId[owner].display_name).toBe("Olive Owner");
    expect(byId[dupe].username).toMatch(/^owner_\d{5}$/);
  });

  it("can only be edited by their owner, and only on allowed columns", async () => {
    await db.as(member, (q) => q("update public.profiles set display_name = 'Hacked' where id = $1", [owner]));
    const [row] = await db.admin<{ display_name: string }>("select display_name from public.profiles where id = $1", [
      owner,
    ]);
    expect(row.display_name).toBe("Olive Owner");
    await expectDenied(db.as(member, (q) => q("update public.profiles set created_at = now() where id = $1", [member])));
  });

  it("are invisible to signed-out visitors", async () => {
    // anon has no table grants at all, so this is refused before RLS runs.
    await expectDenied(db.as(null, (q) => q("select * from public.profiles")));
  });
});

describe("clubs and invites", () => {
  it("make the creator the owner and give the right roles", async () => {
    const roles = await db.admin<{ user_id: string; role: string }>(
      "select user_id, role from public.club_memberships where club_id = $1",
      [clubId],
    );
    const byUser = Object.fromEntries(roles.map((r) => [r.user_id, r.role]));
    expect(byUser).toEqual({ [owner]: "owner", [admin]: "admin", [member]: "member" });
  });

  it("hide the club from people outside it", async () => {
    const rows = await db.as(outsider, (q) => q("select * from public.clubs where id = $1", [clubId]));
    expect(rows).toHaveLength(0);
    const members = await db.as(outsider, (q) => q("select * from public.club_memberships where club_id = $1", [clubId]));
    expect(members).toHaveLength(0);
  });

  it("let a code holder preview the club even when signed out", async () => {
    const code = await db.as(admin, async (q) => {
      const [row] = await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [
        clubId,
      ]);
      return row.code;
    });
    const preview = await db.as(null, (q) => q("select * from public.preview_club_invite($1)", [code]));
    expect(preview).toEqual([expect.objectContaining({ club_name: "Tuesday Readers", role: "member" })]);
    const nothing = await db.as(null, (q) => q("select * from public.preview_club_invite('NOPE')"));
    expect(nothing).toHaveLength(0);
  });

  it("reject expired, revoked and used-up invites", async () => {
    const codes = await db.admin<{ code: string }>(
      `insert into public.club_invites (club_id, expires_at, created_at) values ($1, now() - interval '1 day', now() - interval '2 days') returning code`,
      [clubId],
    );
    const revoked = await db.admin<{ code: string }>(
      "insert into public.club_invites (club_id, revoked_at) values ($1, now()) returning code",
      [clubId],
    );
    const usedUp = await db.admin<{ code: string }>(
      "insert into public.club_invites (club_id, max_uses, use_count) values ($1, 1, 1) returning code",
      [clubId],
    );
    for (const { code } of [...codes, ...revoked, ...usedUp]) {
      await expectDenied(db.as(outsider, (q) => q("select public.redeem_club_invite($1)", [code])));
    }
  });

  it("only let admins invite, and only the owner grant admin", async () => {
    await expectDenied(db.as(member, (q) => q("insert into public.club_invites (club_id) values ($1)", [clubId])));
    await expectDenied(
      db.as(admin, (q) => q("insert into public.club_invites (club_id, role) values ($1, 'admin')", [clubId])),
    );
    await expectDenied(
      db.as(owner, (q) => q("insert into public.club_invites (club_id, role) values ($1, 'owner')", [clubId])),
    );
  });

  it("stop members from promoting themselves", async () => {
    // Role changes only go through set_club_member_role; there is no direct UPDATE grant.
    await expectDenied(
      db.as(member, (q) =>
        q("update public.club_memberships set role = 'owner' where club_id = $1 and user_id = $2", [clubId, member]),
      ),
    );
    await expectDenied(
      db.as(member, (q) => q("select public.set_club_member_role($1, $2, 'admin')", [clubId, member])),
    );
    await expectDenied(db.as(member, (q) => q("insert into public.club_memberships (club_id, user_id) values ($1, $2)", [clubId, outsider])));
    const [row] = await db.admin<{ role: string }>(
      "select role from public.club_memberships where club_id = $1 and user_id = $2",
      [clubId, member],
    );
    expect(row.role).toBe("member");
  });

  it("leave role changes to the owner", async () => {
    // An admin can't demote another admin (then remove them) or promote anyone.
    await expect(
      db.as(admin, (q) => q("select public.set_club_member_role($1, $2, 'admin')", [clubId, member])),
    ).rejects.toThrow(/only the owner/);
    await db.as(owner, (q) => q("select public.set_club_member_role($1, $2, 'admin')", [clubId, member]));
    await db.as(owner, (q) => q("select public.set_club_member_role($1, $2, 'member')", [clubId, member]));
    const [row] = await db.admin<{ role: string }>(
      "select role from public.club_memberships where club_id = $1 and user_id = $2",
      [clubId, member],
    );
    expect(row.role).toBe("member");
  });

  it("keep who created a club or meeting", async () => {
    await db.as(admin, (q) => q("update public.clubs set created_by = $2, description = 'Still us' where id = $1", [clubId, member]));
    const [club] = await db.admin<{ created_by: string; description: string }>(
      "select created_by, description from public.clubs where id = $1",
      [clubId],
    );
    expect(club).toEqual({ created_by: owner, description: "Still us" });
  });

  it("don't let admins rewrite comments whose author deleted their account", async () => {
    const [c] = await db.as(member, (q) =>
      q<{ id: string }>("insert into public.comments (club_book_id, body, anchor_percent) values ($1, 'Mine', 0) returning id", [clubBookId]),
    );
    // What deleting the account leaves behind.
    await db.admin("update public.comments set author_id = null where id = $1", [c.id]);
    await expectDenied(db.as(admin, (q) => q("update public.comments set body = 'Not what they said' where id = $1", [c.id])));
    await db.as(admin, (q) => q("update public.comments set hidden_at = now() where id = $1", [c.id]));
    const [row] = await db.admin<{ body: string; hidden: boolean }>("select body, hidden_at is not null as hidden from public.comments where id = $1", [c.id]);
    expect(row).toEqual({ body: "Mine", hidden: true });
    await db.admin("delete from public.comments where id = $1", [c.id]);
  });

  it("date invites by the server's clock", async () => {
    // A creation time far ahead would have let an admin make an invite that never expires.
    await expectDenied(
      db.as(owner, (q) =>
        q("insert into public.club_invites (club_id, created_at, expires_at) values ($1, now() + interval '50 years', now() + interval '50 years')", [clubId]),
      ),
    );
  });

  it("don't let the owner leave without transferring", async () => {
    const deleted = await db.as(owner, (q) =>
      q("delete from public.club_memberships where club_id = $1 and user_id = $2 returning *", [clubId, owner]),
    );
    expect(deleted).toHaveLength(0);
  });
});

describe("spoiler-safe discussion", () => {
  let earlyComment: string;
  let lateComment: string;

  beforeAll(async () => {
    [earlyComment, lateComment] = await db.as(owner, async (q) => {
      const early = await q<{ id: string }>(
        "insert into public.comments (club_book_id, body, anchor_percent, anchor_label) values ($1, 'Loving the halls', 10, 'Part 1') returning id",
        [clubBookId],
      );
      const late = await q<{ id: string }>(
        "insert into public.comments (club_book_id, body, anchor_percent) values ($1, 'The Other is lying!', 60) returning id",
        [clubBookId],
      );
      return [early[0].id, late[0].id];
    });
  });

  const visibleTo = (user: string) =>
    db.as(user, async (q) =>
      (await q<{ id: string }>("select id from public.comments where club_book_id = $1", [clubBookId])).map((r) => r.id),
    );

  it("shows a member with no progress only position-0 comments", async () => {
    expect(await visibleTo(member)).toEqual([]);
  });

  it("reveals comments as the reader logs progress, in any format", async () => {
    const shelfId = await db.as(member, async (q) => {
      const [row] = await q<{ id: string }>(
        "insert into public.user_books (book_id, total_seconds) values ($1, 36000) returning id",
        [bookId],
      );
      await q(
        "insert into public.progress_events (user_book_id, format, percent, position_seconds) values ($1, 'audiobook', 25, 9000)",
        [row.id],
      );
      return row.id;
    });
    expect(await visibleTo(member)).toEqual([earlyComment]);

    const summary = await db.as(member, (q) => q("select * from public.discussion_summary($1)", [clubBookId]));
    expect(summary[0]).toMatchObject({ visible_count: "1", locked_count: "1", next_locked_percent: "60.00" });

    await db.as(member, (q) =>
      q("insert into public.progress_events (user_book_id, format, percent, page) values ($1, 'physical', 61, 166)", [
        shelfId,
      ]),
    );
    expect((await visibleTo(member)).sort()).toEqual([earlyComment, lateComment].sort());

    const [shelf] = await db.admin<{ status: string; progress_percent: string; format: string }>(
      "select status, progress_percent, format from public.user_books where id = $1",
      [shelfId],
    );
    expect(shelf).toMatchObject({ status: "reading", progress_percent: "61.00", format: "audiobook" });
  });

  it("lets a reader turn the spoiler shield off", async () => {
    expect(await visibleTo(admin)).toEqual([]);
    await db.as(admin, (q) =>
      q("insert into public.user_books (book_id, spoiler_shield) values ($1, false)", [bookId]),
    );
    expect(await visibleTo(admin)).toHaveLength(2);
  });

  it("keeps replies at least as hidden as what they reply to", async () => {
    const [reply] = await db.as(member, (q) =>
      q<{ anchor_percent: string }>(
        "insert into public.comments (club_book_id, parent_id, body, anchor_percent) values ($1, $2, 'Agreed', 0) returning anchor_percent",
        [clubBookId, lateComment],
      ),
    );
    expect(reply.anchor_percent).toBe("60.00");
  });

  it("hides everything from non-members and blocks posting", async () => {
    expect(await visibleTo(outsider)).toEqual([]);
    await expectDenied(
      db.as(outsider, (q) => q("insert into public.comments (club_book_id, body) values ($1, 'hi')", [clubBookId])),
    );
    const summary = await db.as(outsider, (q) => q("select * from public.discussion_summary($1)", [clubBookId]));
    expect(summary).toHaveLength(0);
  });

  it("refuses to let a reader log progress on someone else's shelf", async () => {
    const [shelf] = await db.admin<{ id: string }>(
      "select id from public.user_books where user_id = $1 and book_id = $2",
      [member, bookId],
    );
    await expectDenied(
      db.as(outsider, (q) =>
        q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 100)", [shelf.id]),
      ),
    );
  });

  it("only lets authors edit, and admins hide", async () => {
    await expectDenied(
      db.as(admin, (q) => q("update public.comments set body = 'edited by admin' where id = $1", [earlyComment])),
    );
    await db.as(admin, (q) => q("update public.comments set hidden_at = now() where id = $1", [earlyComment]));
    expect(await visibleTo(member)).not.toContain(earlyComment);
    expect(await visibleTo(owner)).toContain(earlyComment); // authors still see their own

    await db.as(owner, (q) => q("update public.comments set deleted_at = now() where id = $1", [lateComment]));
    const [row] = await db.admin<{ body: string }>("select body from public.comments where id = $1", [lateComment]);
    expect(row.body).toBe("");
  });
});

describe("blocking", () => {
  it("hides a blocked person's comments and profile both ways, and ends friendship", async () => {
    await db.as(member, (q) => q("insert into public.friendships (addressee_id) values ($1)", [outsider]));
    await db.as(outsider, (q) =>
      q("update public.friendships set status = 'accepted' where addressee_id = $1", [outsider]),
    );

    const fresh = await db.as(owner, async (q) => {
      const [row] = await q<{ id: string }>(
        "insert into public.comments (club_book_id, body) values ($1, 'Welcome all') returning id",
        [clubBookId],
      );
      return row.id;
    });
    const before = await db.as(member, (q) => q("select id from public.comments where id = $1", [fresh]));
    expect(before).toHaveLength(1);

    await db.as(owner, (q) => q("insert into public.blocks (blocked_id) values ($1)", [member]));
    const after = await db.as(member, (q) => q("select id from public.comments where id = $1", [fresh]));
    expect(after).toHaveLength(0);
    const profile = await db.as(member, (q) => q("select id from public.profiles where id = $1", [owner]));
    expect(profile).toHaveLength(0);
    const reverse = await db.as(owner, (q) => q("select id from public.profiles where id = $1", [member]));
    expect(reverse).toHaveLength(0);
    // The blocked person can't see the block itself.
    const blocks = await db.as(member, (q) => q("select * from public.blocks"));
    expect(blocks).toHaveLength(0);

    await db.as(member, (q) => q("insert into public.blocks (blocked_id) values ($1)", [outsider]));
    const friendships = await db.admin("select * from public.friendships");
    expect(friendships).toHaveLength(0);
    await expectDenied(db.as(outsider, (q) => q("insert into public.friendships (addressee_id) values ($1)", [member])));

    // Clean up so later tests start from a known state.
    await db.admin("delete from public.blocks");
  });
});

describe("shelves", () => {
  it("are visible to friends and clubmates but not strangers", async () => {
    const shelfOf = (viewer: string) =>
      db.as(viewer, (q) => q("select id from public.user_books where user_id = $1", [member]));
    expect(await shelfOf(owner)).toHaveLength(1); // clubmate
    expect(await shelfOf(friend)).toHaveLength(0); // not yet a friend
    await db.as(friend, (q) => q("insert into public.friendships (addressee_id) values ($1)", [member]));
    // Only the addressee can accept.
    await db.as(friend, (q) => q("update public.friendships set status = 'accepted'"));
    expect(await shelfOf(friend)).toHaveLength(0);
    await db.as(member, (q) => q("update public.friendships set status = 'accepted' where requester_id = $1", [friend]));
    expect(await shelfOf(friend)).toHaveLength(1);
    expect(await shelfOf(outsider)).toHaveLength(0);
  });
});

describe("cover palettes", () => {
  it("are read by any signed-in reader and written only by the server", async () => {
    const url = "https://covers.openlibrary.org/b/id/12345-L.jpg";
    await db.admin("insert into public.cover_palettes (cover_url, base, accent, ink) values ($1, '#18285a', '#ebc83c', '#ebc83c')", [url]);
    const seen = await db.as(outsider, (q) => q<{ base: string }>("select base from public.cover_palettes where cover_url = $1", [url]));
    expect(seen).toEqual([{ base: "#18285a" }]);
    await expectDenied(
      db.as(member, (q) =>
        q("insert into public.cover_palettes (cover_url, base, accent, ink) values ('https://example.com/x.jpg', '#000000', '#ffffff', '#ffffff')"),
      ),
    );
    await expectDenied(db.as(member, (q) => q("update public.cover_palettes set base = '#000000'")));
    await expectDenied(db.as(member, (q) => q("delete from public.cover_palettes")));
    // Colors must be real colors, or none at all for a cover that couldn't be read.
    await expectDenied(db.admin("insert into public.cover_palettes (cover_url, base, accent, ink) values ('https://a.example/b.jpg', 'red', '#000000', '#ffffff')"));
    await db.admin("insert into public.cover_palettes (cover_url, failed) values ('https://a.example/gone.jpg', true)");
  });
});

describe("a club book's finish date", () => {
  const set = (who: string, day: string | null) =>
    db.as(who, (q) => q<{ id: string }>("update public.club_books set finish_by = $2 where id = $1 returning id", [clubBookId, day]));
  const read = async (who: string) =>
    (await db.as(who, (q) => q<{ day: string | null }>("select finish_by::text as day from public.club_books where id = $1", [clubBookId])))[0]?.day;

  it("is the owner's and admins' to set and take away, and every member's to see", async () => {
    expect(await set(admin, "2027-01-14")).toHaveLength(1);
    expect(await read(member)).toBe("2027-01-14");
    expect(await read(outsider)).toBeUndefined();

    expect(await set(member, "2027-02-01")).toHaveLength(0);
    expect(await set(outsider, "2027-02-01")).toHaveLength(0);
    expect(await read(member)).toBe("2027-01-14");

    expect(await set(owner, null)).toHaveLength(1);
    expect(await read(member)).toBeNull();
  });
});

describe("meetings", () => {
  it("are created by admins and RSVP'd by members", async () => {
    await expectDenied(
      db.as(member, (q) =>
        q("insert into public.meetings (club_id, title, starts_at, timezone) values ($1, 'Chat', now(), 'UTC')", [clubId]),
      ),
    );
    const [meeting] = await db.as(admin, (q) =>
      q<{ id: string }>(
        "insert into public.meetings (club_id, club_book_id, title, starts_at, timezone) values ($1, $2, 'Piranesi wrap-up', now() + interval '7 days', 'America/New_York') returning id",
        [clubId, clubBookId],
      ),
    );
    await db.as(member, (q) =>
      q("insert into public.meeting_rsvps (meeting_id, response) values ($1, 'going')", [meeting.id]),
    );
    await expectDenied(
      db.as(outsider, (q) =>
        q("insert into public.meeting_rsvps (meeting_id, response) values ($1, 'going')", [meeting.id]),
      ),
    );
    const seen = await db.as(outsider, (q) => q("select * from public.meetings where id = $1", [meeting.id]));
    expect(seen).toHaveLength(0);
  });
});

describe("reports", () => {
  it("route club content reports to that club's admins only", async () => {
    const [comment] = await db.admin<{ id: string }>(
      "select id from public.comments where club_book_id = $1 and deleted_at is null limit 1",
      [clubBookId],
    );
    await db.as(member, (q) =>
      q("insert into public.reports (subject_type, subject_id, reason) values ('comment', $1, 'spoilers')", [comment.id]),
    );
    const adminView = await db.as(admin, (q) => q<{ club_id: string }>("select club_id from public.reports"));
    expect(adminView).toEqual([{ club_id: clubId }]);
    const otherView = await db.as(friend, (q) => q("select * from public.reports"));
    expect(otherView).toHaveLength(0);

    await expectDenied(
      db.as(outsider, (q) =>
        q("insert into public.reports (subject_type, subject_id, reason) values ('comment', $1, 'spam')", [comment.id]),
      ),
    );

    await db.as(admin, (q) => q("update public.reports set status = 'actioned'"));
    const [resolved] = await db.admin<{ resolved_by: string }>("select resolved_by from public.reports");
    expect(resolved.resolved_by).toBe(admin);
  });
});

describe("signed-out access", () => {
  it("reads nothing from any table", async () => {
    for (const table of ["clubs", "club_memberships", "books", "user_books", "comments", "meetings", "reports", "cover_palettes"]) {
      const rows = await db.as(null, (q) => q(`select * from public.${table}`)).catch(() => []);
      expect(rows, table).toHaveLength(0);
    }
  });

  it("can name a shared book for its link preview, and nothing more", async () => {
    const rows = await db.as(null, (q) => q("select * from public.book_link_preview($1)", [bookId]));
    expect(rows).toEqual([{ title: "Piranesi", authors: ["Susanna Clarke"], cover_url: null }]);
    const missing = await db.as(null, (q) =>
      q("select * from public.book_link_preview('00000000-0000-0000-0000-000000000000')"),
    );
    expect(missing).toHaveLength(0);
  });
});

describe("when a club started its book", () => {
  const started = async (id: string) =>
    (await db.admin<{ at: Date | null; age: number | null }>(
      "select started_at as at, extract(epoch from now() - started_at)::float8 as age from public.club_books where id = $1",
      [id],
    ))[0];
  const status = (id: string, to: string) =>
    db.as(admin, (q) => q("update public.club_books set status = $2::public.club_book_status where id = $1", [id, to]));

  it("is stamped when a book becomes the current one, not when it waits in Up next", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ('A Book Up Next', '{Someone}') returning id");
    const [cb] = await db.as(admin, (q) =>
      q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'upcoming') returning id", [clubId, book.id]),
    );
    expect((await started(cb.id)).at).toBeNull();

    await status(cb.id, "current");
    expect((await started(cb.id)).age).toBeLessThan(60);

    // Another change to the same book, and finishing it, leave the start alone.
    await db.admin("update public.club_books set started_at = now() - interval '20 days' where id = $1", [cb.id]);
    await db.as(admin, (q) => q("update public.club_books set finish_by = current_date + 9 where id = $1", [cb.id]));
    // What the apps send when an admin picks the book the club is already reading.
    await db.as(admin, (q) =>
      q(
        `insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current')
         on conflict (club_id, book_id) do update set club_id = excluded.club_id, book_id = excluded.book_id, status = excluded.status`,
        [clubId, book.id],
      ),
    );
    await status(cb.id, "finished");
    expect((await started(cb.id)).age).toBeGreaterThan(19 * 86_400);

    // Reading it again counts from the new start.
    await status(cb.id, "current");
    expect((await started(cb.id)).age).toBeLessThan(60);
  });
});
