import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let ana: string;
let ben: string; // Ana's friend
let cy: string; // Ben's friend, not Ana's
let stranger: string;
let operator: string;
let book: string;
let other: string;

interface BuddyRead {
  id: string;
  my_status: string;
  book: { id: string; title: string };
  members: { id: string; status: string; percent: number | null }[];
}

const kinds = async (user: string) =>
  (await db.admin<{ kind: string }>("select kind from public.notifications where user_id = $1 order by created_at, kind", [user])).map((r) => r.kind);

const send = (from: string, to: string, kind: "recommend" | "spot", bookId: string, body: string | null, percent: number | null = null) =>
  db.as(from, (q) =>
    q<{ id: string; reached_at: string | null; outcome: string | null }>(
      "insert into public.friend_notes (recipient_id, book_id, kind, percent, body) values ($1, $2, $3, $4, $5) returning id, reached_at, outcome",
      [to, bookId, kind, percent, body],
    ),
  );

const readable = (viewer: string) =>
  db.as(viewer, (q) => q<{ id: string; body: string | null; kind: string }>("select id, body, kind from public.friend_notes order by created_at"));

const waiting = (viewer: string, bookId: string | null = null) =>
  db.as(viewer, (q) => q<{ id: string; percent: string; author_display_name: string }>("select * from public.waiting_notes($1)", [bookId]));

const setProgress = (user: string, bookId: string, percent: number, status = "reading") =>
  db.as(user, (q) =>
    q(
      `insert into public.user_books (book_id, status, progress_percent) values ($1, $2, $3)
       on conflict (user_id, book_id) do update set status = excluded.status, progress_percent = excluded.progress_percent`,
      [bookId, status, percent],
    ),
  );

beforeAll(async () => {
  db = await createTestDb();
  ana = await db.createUser("fb-ana@example.com");
  ben = await db.createUser("fb-ben@example.com");
  cy = await db.createUser("fb-cy@example.com");
  stranger = await db.createUser("fb-stranger@example.com");
  operator = await db.createUser("fb-op@example.com");
  await db.admin("insert into app.operators (user_id) values ($1)", [operator]);
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($2, $3, 'accepted')", [ana, ben, cy]);
  [book, other] = (await db.admin<{ id: string }>("insert into public.books (title) values ('Piranesi'), ('Dune') returning id")).map((r) => r.id);
});

afterAll(async () => {
  await db?.close();
});

describe("recommend a book to a friend", () => {
  let rec: string;

  it("reaches a friend at once, with a notification", async () => {
    const [row] = await send(ana, ben, "recommend", book, "  You will love the House.  ");
    rec = row.id;
    expect(row.outcome).toBeNull();
    expect((await readable(ben)).find((n) => n.id === rec)?.body).toBe("You will love the House.");
    expect(await kinds(ben)).toContain("recommendation");
  });

  it("is for friends only, once per book, and never to yourself", async () => {
    await expect(send(ana, stranger, "recommend", book, null)).rejects.toThrow(/row-level security/);
    await expect(send(ana, cy, "recommend", book, null)).rejects.toThrow(/row-level security/);
    await expect(send(ana, ben, "recommend", book, "again")).rejects.toThrow(/friend_notes_one_recommendation/);
    await expect(send(ana, ana, "recommend", book, null)).rejects.toThrow();
    await expect(send(ana, ben, "recommend", other, "x".repeat(281))).rejects.toThrow(/friend_notes_body_length/);
  });

  it("can't be read by anyone else", async () => {
    expect(await readable(cy)).toEqual([]);
    expect(await readable(stranger)).toEqual([]);
  });

  it("tells the sender when the friend adds the book", async () => {
    await setProgress(ben, book, 0, "want_to_read");
    const [row] = await db.admin<{ outcome: string }>("select outcome from public.friend_notes where id = $1", [rec]);
    expect(row.outcome).toBe("added");
    expect(await kinds(ana)).toContain("recommendation_added");
  });

  it("can be put away quietly", async () => {
    const [row] = await send(ana, ben, "recommend", other, null);
    await db.as(ben, (q) => q("select public.dismiss_recommendation($1)", [row.id]));
    const [after] = await db.admin<{ outcome: string }>("select outcome from public.friend_notes where id = $1", [row.id]);
    expect(after.outcome).toBe("dismissed");
    // Only the recipient can.
    const [second] = await send(ben, ana, "recommend", other, null);
    await db.as(cy, (q) => q("select public.dismiss_recommendation($1)", [second.id]));
    expect((await db.admin<{ outcome: string | null }>("select outcome from public.friend_notes where id = $1", [second.id]))[0].outcome).toBeNull();
  });
});

describe("a note waiting at a spot", () => {
  let note: string;

  it("is withheld until the friend gets there, though they know it's waiting", async () => {
    await setProgress(ben, book, 20);
    const [row] = await send(ana, ben, "spot", book, "THE STATUES. I can't.", 45);
    note = row.id;
    expect(row.reached_at).toBeNull();
    expect((await readable(ben)).some((n) => n.id === note)).toBe(false);
    const w = await waiting(ben);
    expect(w).toHaveLength(1);
    expect(Number(w[0].percent)).toBe(45);
    expect(w[0]).not.toHaveProperty("body");
    expect(await waiting(ben, other)).toEqual([]);
    // The author still sees their own note.
    expect((await readable(ana)).some((n) => n.id === note)).toBe(true);
    // The notification says where, never what.
    const [n] = await db.admin<{ data: Record<string, unknown> }>("select data from public.notifications where user_id = $1 and kind = 'spot_note'", [ben]);
    expect(n.data.snippet).toBeUndefined();
    expect(Number(n.data.percent)).toBe(45);
  });

  it("opens when their progress reaches it, and says so", async () => {
    await setProgress(ben, book, 44);
    expect((await readable(ben)).some((n) => n.id === note)).toBe(false);
    await setProgress(ben, book, 45);
    expect((await readable(ben)).find((n) => n.id === note)?.body).toBe("THE STATUES. I can't.");
    expect(await waiting(ben)).toEqual([]);
    expect(await kinds(ben)).toContain("spot_note_reached");
    expect(await db.admin("select 1 from public.notifications where user_id = $1 and kind = 'spot_note' and read_at is null", [ben])).toEqual([]);
  });

  it("is readable right away when they're already past it, or have finished", async () => {
    const [past] = await send(ana, ben, "spot", book, "Called it.", 10);
    expect(past.reached_at).not.toBeNull();
    const [later] = await send(ana, ben, "spot", book, "The ending!", 100);
    expect(later.reached_at).toBeNull();
    await setProgress(ben, book, 60, "finished");
    expect((await readable(ben)).some((n) => n.id === later.id)).toBe(true);
  });

  it("stays locked for a friend who hasn't started the book", async () => {
    const [row] = await send(ben, cy, "spot", book, "Wait for it.", 5);
    expect(row.reached_at).toBeNull();
    expect((await readable(cy)).some((n) => n.id === row.id)).toBe(false);
    expect(await waiting(cy)).toHaveLength(1);
  });

  it("needs a place and words", async () => {
    await expect(send(ana, ben, "spot", book, null, 50)).rejects.toThrow(/friend_notes_spot/);
    await expect(send(ana, ben, "spot", book, "hm", null)).rejects.toThrow(/friend_notes_spot/);
  });

  it("can be reported by the friend who got it, and removed by an operator", async () => {
    await db.as(ben, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('friend_note', $1, 'harassment')", [note]));
    await expect(
      db.as(cy, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('friend_note', $1, 'spam')", [note])),
    ).rejects.toThrow(/unknown note/);
    const reports = await db.as(operator, (q) =>
      q<{ id: string; content: string; target_user_id: string }>("select id, content, target_user_id from public.operator_reports() where subject_type = 'friend_note'"),
    );
    expect(reports).toHaveLength(1);
    expect(reports[0]).toMatchObject({ content: "THE STATUES. I can't.", target_user_id: ana });
    await db.as(operator, (q) => q("select public.operator_resolve_report($1, 'remove')", [reports[0].id]));
    expect(await db.admin("select 1 from public.friend_notes where id = $1", [note])).toEqual([]);
  });

  it("is hidden across a block, and either side can clear it", async () => {
    const [row] = await send(ana, ben, "spot", book, "One more.", 1);
    expect((await readable(ben)).some((n) => n.id === row.id)).toBe(true);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [ben, ana]);
    expect((await readable(ben)).some((n) => n.id === row.id)).toBe(false);
    await db.admin("delete from public.blocks where blocker_id = $1 and blocked_id = $2", [ben, ana]);
    // Blocking ended the friendship; make them friends again for what follows.
    await db.admin(
      "insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted') on conflict do nothing",
      [ana, ben],
    );
    expect(await db.as(cy, (q) => q("delete from public.friend_notes where id = $1 returning id", [row.id]))).toEqual([]);
    expect(await db.as(ben, (q) => q("delete from public.friend_notes where id = $1 returning id", [row.id]))).toHaveLength(1);
  });
});

describe("buddy reads", () => {
  let id: string;
  const read = async (viewer: string) => (await db.as(viewer, (q) => q<{ r: BuddyRead | null }>("select public.buddy_read($1) as r", [id])))[0].r;

  it("starts with friends only", async () => {
    await expect(db.as(ana, (q) => q("select public.start_buddy_read($1, $2)", [other, [stranger]]))).rejects.toThrow(/not_friends/);
    await expect(db.as(ana, (q) => q("select public.start_buddy_read($1, $2)", [other, []]))).rejects.toThrow(/buddy_read_alone/);
    id = (await db.as(ana, (q) => q<{ id: string }>("select public.start_buddy_read($1, $2) as id", [other, [ben]])))[0].id;
    expect(await kinds(ben)).toContain("buddy_invite");
    expect(await read(stranger)).toBeNull();
  });

  it("shows an invited friend who is in it, but no progress until they join", async () => {
    await setProgress(ana, other, 30);
    const invited = await read(ben);
    expect(invited?.my_status).toBe("invited");
    expect(invited?.members.map((m) => m.status).sort()).toEqual(["invited", "joined"]);
    expect(invited?.members.every((m) => m.percent === null)).toBe(true);
  });

  it("shares progress between readers who joined, whatever their shelf privacy", async () => {
    await db.as(ben, (q) => q("select public.answer_buddy_read($1, true)", [id]));
    await setProgress(ben, other, 12);
    expect(await kinds(ana)).toContain("buddy_joined");
    const mine = await read(ana);
    expect(mine?.members.find((m) => m.id === ben)?.percent).toBe(12);
    expect(mine?.members.find((m) => m.id === ana)?.percent).toBe(30);
    const list = (await db.as(ben, (q) => q<{ r: BuddyRead[] }>("select public.my_buddy_reads() as r")))[0].r;
    expect(list.map((r) => r.id)).toContain(id);
  });

  it("lets buddies who aren't friends leave each other notes in that book only", async () => {
    await db.as(ben, (q) => q("select public.invite_to_buddy_read($1, $2)", [id, [cy]]));
    await expect(send(ana, cy, "spot", other, "Not yet buddies.", 5)).rejects.toThrow(/row-level security/);
    await db.as(cy, (q) => q("select public.answer_buddy_read($1, true)", [id]));
    const [row] = await send(ana, cy, "spot", other, "Chapter 3!", 20);
    expect(row.reached_at).toBeNull();
    await expect(send(ana, cy, "spot", book, "Another book.", 5)).rejects.toThrow(/row-level security/);
    await expect(db.as(stranger, (q) => q("select public.invite_to_buddy_read($1, $2)", [id, [ana]]))).rejects.toThrow(/not in that buddy read/);
  });

  it("ends when the last reader leaves", async () => {
    for (const who of [ana, ben]) await db.as(who, (q) => q("select public.leave_buddy_read($1)", [id]));
    expect((await db.admin<{ ended_at: string | null }>("select ended_at from public.buddy_reads where id = $1", [id]))[0].ended_at).toBeNull();
    expect(await read(ana)).toBeNull();
    await db.as(cy, (q) => q("select public.leave_buddy_read($1)", [id]));
    expect((await db.admin<{ ended_at: string | null }>("select ended_at from public.buddy_reads where id = $1", [id]))[0].ended_at).not.toBeNull();
    await expect(db.as(cy, (q) => q("select public.leave_buddy_read($1)", [id]))).rejects.toThrow(/not in that buddy read/);
  });
});
