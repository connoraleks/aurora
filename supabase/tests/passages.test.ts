import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;
let clubBookId: string;
let bookId: string;

interface Passage {
  id: string;
  kind: string;
  quote: string | null;
  label: string | null;
  from_percent: number;
  anchor_percent: number;
  comment_count: number;
  reactions: { kind: string; count: number; mine: boolean }[];
}
interface Thread {
  passage: Passage;
  comments: { id: string; body: string; parent_id: string | null; passage_id: string; author: { display_name: string } | null }[];
}
interface Mark {
  kind?: string;
  quote?: string | null;
  from?: number;
  to?: number;
  label?: string | null;
  reaction?: string | null;
  comment?: string | null;
}

const QUOTE = "“The rain,” she said, “was never the problem.”";

const place = (user: string, percent: number, extra = "") =>
  db.admin(`update public.user_books set progress_percent = $3 ${extra} where user_id = $1 and book_id = $2`, [user, bookId, percent]);
const mark = (user: string, m: Mark) =>
  db.as(user, async (q) =>
    (
      await q<{ id: string }>("select public.mark_passage($1, $2, $3, $4, $5, $6, $7, $8) as id", [
        clubBookId,
        m.kind ?? "text",
        m.quote === undefined ? QUOTE : m.quote,
        m.from ?? 40.1,
        m.to ?? 40.2,
        m.label === undefined ? "Page 112" : m.label,
        m.reaction ?? null,
        m.comment ?? null,
      ])
    )[0].id,
  );
const passages = (user: string, reached: number | null = null) =>
  db.as(user, async (q) => (await q<{ r: { passages: Passage[]; next: number | null } }>("select public.club_passages($1, $2) as r", [clubBookId, reached]))[0].r);
const thread = (user: string, id: string, reached: number | null = null) =>
  db.as(user, async (q) => (await q<{ r: Thread | null }>("select public.passage_thread($1, $2) as r", [id, reached]))[0].r);
const react = (user: string, id: string, kind: string, on = true, reached: number | null = null) =>
  db.as(user, (q) => q("select public.set_passage_reaction($1, $2, $3, $4)", [id, kind, on, reached]));

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("passages-owner@example.com");
  ana = await db.createUser("passages-ana@example.com");
  ben = await db.createUser("passages-ben@example.com");
  outsider = await db.createUser("passages-out@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Night Owls') as id"))[0].id);
  const [{ code }] = await db.as(owner, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
  );
  for (const u of [ana, ben]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
  bookId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.upsert_book('Angel Down') as id"))[0].id);
  clubBookId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [clubId, bookId]))[0].id,
  );
  for (const u of [owner, ana, ben]) await db.as(u, (q) => q("insert into public.user_books (book_id, status) values ($1, 'reading')", [bookId]));
});

afterAll(async () => {
  await db?.close();
});

beforeEach(async () => {
  await db.admin("delete from public.passages");
  await db.admin("delete from public.comments");
  await db.admin("delete from public.blocks");
  await place(owner, 60);
  await place(ana, 50);
  await place(ben, 10);
});

describe("the spoiler lock", () => {
  it("opens a passage once you are past its end, not before", async () => {
    const id = await mark(ana, { reaction: "love", comment: "Oh no." });
    expect((await passages(ben)).passages).toEqual([]);
    expect(await thread(ben, id)).toBeNull();
    await place(ben, 40.19);
    expect((await passages(ben)).passages).toEqual([]);
    await place(ben, 40.2);
    expect((await passages(ben)).passages).toMatchObject([
      { id, quote: QUOTE, label: "Page 112", comment_count: 1, reactions: [{ kind: "love", count: 1, mine: false }] },
    ]);
    expect((await thread(ben, id))?.comments.map((c) => c.body)).toEqual(["Oh no."]);
  });

  it("locks at the passage, wherever the writer's saved place is", async () => {
    await place(ana, 0.18);
    await mark(ana, { comment: "Oh no." });
    const [c] = await db.admin<{ anchor_percent: string }>("select anchor_percent from public.comments");
    expect(Number(c.anchor_percent)).toBe(40.2);
  });

  it("rounds the end up, never down", async () => {
    await mark(ana, { from: 40.104, to: 40.2001, reaction: "love" });
    expect((await passages(ana)).passages[0]).toMatchObject({ from_percent: 40.1, anchor_percent: 40.21 });
  });

  it("counts the page on screen, up to 5 points past the saved place", async () => {
    await mark(ana, { from: 14, to: 15, quote: "One line.", reaction: "love" });
    await mark(ana, { from: 14, to: 15.01, quote: "Another line.", reaction: "love" });
    expect((await passages(ben, 12)).passages).toEqual([]);
    expect((await passages(ben, 100)).passages.map((p) => p.quote)).toEqual(["One line."]);
    expect((await passages(ben, 100)).next).toBe(15.01);
  });

  it("says where the next one is, without saying what", async () => {
    await mark(ana, { to: 40.2, reaction: "love" });
    await mark(ana, { quote: "Later.", from: 44, to: 45, comment: "Wow." });
    expect(await passages(ben)).toEqual({ passages: [], next: 40.2 });
    await place(ben, 41);
    expect((await passages(ben)).next).toBe(45);
    await place(ben, 46);
    expect((await passages(ben)).next).toBeNull();
  });

  it("keeps the tables themselves to your own rows", async () => {
    await mark(ana, { reaction: "love", comment: "Oh no." });
    for (const table of ["passages", "passage_reactions", "comments"]) {
      expect(await db.as(ben, (q) => q(`select * from public.${table}`)), table).toEqual([]);
      expect(await db.as(ana, (q) => q(`select * from public.${table}`)), table).toHaveLength(1);
    }
    await expect(
      db.as(ana, (q) => q("insert into public.passages (club_book_id, kind, from_percent, anchor_percent) values ($1, 'pages', 0, 0)", [clubBookId])),
    ).rejects.toThrow(/permission denied/);
  });

  it("always shows you your own marks, but not what others left there ahead of you", async () => {
    await mark(ana, { reaction: "love", comment: "Ana's." });
    const id = await mark(ben, { reaction: "wow" });
    expect((await passages(ben)).passages).toMatchObject([{ id, comment_count: 0, reactions: [{ kind: "wow", count: 1, mine: true }] }]);
  });
});

describe("one spot, one passage", () => {
  it("joins the same words from two editions", async () => {
    const a = await mark(ana, { reaction: "love" });
    const b = await mark(owner, { quote: '"The rain," she said, "was never  the problem."', from: 41.9, to: 42, reaction: "love" });
    expect(b).toBe(a);
    expect((await passages(owner)).passages).toMatchObject([{ quote: QUOTE, reactions: [{ kind: "love", count: 2, mine: true }] }]);
  });

  it("keeps the same words far apart as two", async () => {
    const a = await mark(ana, { quote: "Yes.", from: 10, to: 10.1, reaction: "love" });
    const b = await mark(ana, { quote: "Yes.", from: 30, to: 30.1, reaction: "love" });
    expect(b).not.toBe(a);
  });

  it("joins the same page or chapter, not the next one", async () => {
    const page = { kind: "pages", quote: null, reaction: "love" };
    const a = await mark(ana, { ...page, from: 20, to: 20.3 });
    expect(await mark(owner, { ...page, from: 20, to: 20.3 })).toBe(a);
    expect(await mark(owner, { ...page, from: 20.3, to: 20.6 })).not.toBe(a);
    expect(await mark(owner, { ...page, from: 19.7, to: 20.3 })).not.toBe(a);
    const ch = { kind: "chapter", quote: null, label: "3. Weather", reaction: "love" };
    const c = await mark(ana, { ...ch, from: 20, to: 30 });
    expect(await mark(owner, { ...ch, from: 20.5, to: 30.7 })).toBe(c);
  });

  it("never lowers a comment below where its writer was", async () => {
    await mark(ana, { reaction: "love" });
    await mark(owner, { from: 42, to: 42.5, comment: "Same words, later page." });
    await place(ben, 41);
    expect((await passages(ben)).passages).toMatchObject([{ comment_count: 0 }]);
    await place(ben, 42.5);
    expect((await passages(ben)).passages).toMatchObject([{ comment_count: 1 }]);
  });
});

describe("comments on a passage", () => {
  const reply = (user: string, parent: string, extra = "") =>
    db.as(user, async (q) =>
      (
        await q<{ passage_id: string; anchor_percent: string }>(
          `insert into public.comments (club_book_id, parent_id, body, anchor_percent) values ($1, $2, 'Agreed.', 0) returning passage_id, anchor_percent ${extra}`,
          [clubBookId, parent],
        )
      )[0],
    );

  it("a reply is about the same passage, and as locked", async () => {
    const id = await mark(ana, { comment: "Oh no." });
    const first = (await thread(owner, id))!.comments[0];
    const r = await reply(owner, first.id);
    expect(r.passage_id).toBe(id);
    expect(Number(r.anchor_percent)).toBe(40.2);
    expect((await thread(ana, id))!.comments.map((c) => c.parent_id)).toEqual([null, first.id]);
  });

  it("can't be anchored early or moved to another passage", async () => {
    const id = await mark(ana, { reaction: "love" });
    const other = await mark(ana, { quote: "Later.", from: 44, to: 45, reaction: "love" });
    const [c] = await db.as(owner, (q) =>
      q<{ id: string; anchor_percent: string }>(
        "insert into public.comments (club_book_id, passage_id, body, anchor_percent) values ($1, $2, 'Hi', 0) returning id, anchor_percent",
        [clubBookId, id],
      ),
    );
    expect(Number(c.anchor_percent)).toBe(40.2);
    await expect(db.as(owner, (q) => q("update public.comments set passage_id = $2 where id = $1", [c.id, other]))).rejects.toThrow(/cannot move/);
  });

  it("can't point at another club's passage", async () => {
    const id = await mark(ana, { reaction: "love" });
    const club2 = await db.as(outsider, async (q) => (await q<{ id: string }>("select public.create_club('Elsewhere') as id"))[0].id);
    const [cb] = await db.as(outsider, (q) =>
      q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [club2, bookId]),
    );
    await expect(
      db.as(outsider, (q) => q("insert into public.comments (club_book_id, passage_id, body, anchor_percent) values ($1, $2, 'Hi', 0)", [cb.id, id])),
    ).rejects.toThrow(/same discussion/);
  });

  it("tells clubmates who have been there, and nobody else", async () => {
    await db.admin("delete from public.notifications");
    await mark(ana, { comment: "Oh no." });
    const told = await db.admin<{ user_id: string }>("select user_id from public.notifications");
    expect(told.map((n) => n.user_id)).toEqual([owner]);
  });

  it("a hidden comment leaves the passage for members, and stays for admins", async () => {
    const id = await mark(ana, { comment: "Rude." });
    await place(ben, 90);
    await db.as(owner, (q) => q("update public.comments set hidden_at = now()"));
    expect((await passages(ben)).passages).toEqual([]);
    expect(await thread(ben, id)).toBeNull();
    expect((await passages(owner)).passages).toMatchObject([{ comment_count: 0 }]);
    expect((await thread(owner, id))!.comments).toHaveLength(1);
  });

  it("goes with the club's book", async () => {
    await mark(ana, { comment: "Oh no.", reaction: "love" });
    const [extra] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, public.upsert_book('Another'), 'upcoming') returning id", [clubId]),
    );
    await db.as(owner, (q) => q("select public.mark_passage($1, 'pages', null, 1, 2, null, null, 'Hello')", [extra.id]));
    await db.as(owner, (q) => q("delete from public.club_books where id = $1", [extra.id]));
    expect(await db.admin("select 1 from public.passages")).toHaveLength(1);
  });
});

describe("reactions", () => {
  it("adds and takes back, and an empty passage disappears", async () => {
    const id = await mark(ana, { reaction: "love" });
    await react(owner, id, "fire");
    await react(owner, id, "fire");
    expect((await passages(ana)).passages[0].reactions).toEqual([
      { kind: "love", count: 1, mine: true },
      { kind: "fire", count: 1, mine: false },
    ]);
    await react(owner, id, "fire", false);
    await react(ana, id, "love", false);
    expect((await passages(owner)).passages).toEqual([]);
    expect(await thread(ana, id)).toBeNull();
  });

  it("needs a passage you can see", async () => {
    const id = await mark(ana, { reaction: "love" });
    await expect(react(ben, id, "love")).rejects.toThrow(/can't react/);
    await expect(react(outsider, id, "love")).rejects.toThrow(/can't react/);
    await place(ben, 38);
    await react(ben, id, "love", true, 40.2);
  });

  it("takes only the listed emoji", async () => {
    await expect(mark(ana, { reaction: "poop" })).rejects.toThrow(/passage_reactions_kind/);
  });
});

describe("who can mark", () => {
  it("members only", async () => {
    await expect(mark(outsider, { reaction: "love" })).rejects.toThrow(/only members/);
    await mark(ana, { reaction: "love" });
    expect(await passages(outsider)).toEqual({ passages: [], next: null });
    await expect(db.as(null, (q) => q("select public.club_passages($1)", [clubBookId]))).rejects.toThrow(/permission denied/);
  });

  it("needs something to say, and words within the limit", async () => {
    await expect(mark(ana, {})).rejects.toThrow(/pick a reaction/);
    await expect(mark(ana, { quote: " … ", reaction: "love" })).rejects.toThrow(/pick some words/);
    await expect(mark(ana, { quote: "a".repeat(1001), reaction: "love" })).rejects.toThrow(/passages_quote/);
    await mark(ana, { quote: "Да, конечно", reaction: "love" });
    await expect(mark(ana, { kind: "comic", quote: null, reaction: "love" })).rejects.toThrow(/passages_kind/);
  });

  it("hides both sides of a block, except from the club's admins", async () => {
    await place(ben, 90);
    const id = await mark(ana, { reaction: "love", comment: "Oh no." });
    await db.as(ben, (q) => q("insert into public.blocks (blocked_id) values ($1)", [ana]));
    expect(await passages(ben)).toEqual({ passages: [], next: null });
    expect(await thread(ben, id)).toBeNull();
    await mark(ben, { quote: "Ben's line.", reaction: "wow" });
    expect((await passages(ana)).passages.map((p) => p.id)).toEqual([id]);
    expect((await passages(owner)).passages).toHaveLength(2);
  });

  it("survives its first reader deleting their account", async () => {
    const leaving = await db.createUser("passages-leaving@example.com");
    await db.admin("insert into public.club_memberships (club_id, user_id) values ($1, $2)", [clubId, leaving]);
    const id = await mark(leaving, { reaction: "love", comment: "Bye." });
    await react(owner, id, "wow");
    await db.as(leaving, (q) => q("select public.delete_my_account()"));
    expect((await passages(owner)).passages).toMatchObject([{ id, reactions: [{ kind: "wow", count: 1, mine: true }] }]);
  });
});
