import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let ana: string; // owns the club, Ben's friend
let ben: string; // member, Ana's friend
let cy: string; // member, nobody's friend
let dee: string; // in no club, Ana's friend
let stranger: string;
let club: string;
let clubChat: string;
let book: string; // the club's current book
let other: string; // a book only Ana has

interface Message {
  id: string;
  kind: "text" | "event";
  state: "open" | "covered" | "deleted" | "hidden";
  body: string | null;
  event: { type: string; title?: string; meeting_id?: string; starts_at?: string; canceled?: boolean } | null;
  author: { id: string };
  book: { id: string; title: string } | null;
  percent: number | null;
  can_reveal: boolean;
  hidden: boolean;
  covered_by_other: boolean;
  reply: { id: string; state: string; body: string | null } | null;
  reactions: { kind: string; count: number; mine: boolean }[];
}
interface Page { messages: Message[]; next: { before: string; before_id: string } | null }
interface Conversation {
  id: string;
  kind: "club" | "friends";
  unread: number;
  muted: boolean;
  writing: string;
  last: Message | null;
  club: { id: string; name: string } | null;
  friend: { id: string } | null;
}
interface Extra { reply?: string; book?: string; percent?: number; client?: string }

const send = async (from: string, chat: string, body: string, x: Extra = {}) =>
  (
    await db.as(from, (q) =>
      q<{ id: string }>("select public.send_message($1, $2, $3, $4, $5, $6) as id", [
        chat, body, x.client ?? randomUUID(), x.reply ?? null, x.book ?? null, x.percent ?? null,
      ]),
    )
  )[0].id;
const page = async (viewer: string, chat: string, before?: Page["next"], limit = 50) =>
  (await db.as(viewer, (q) => q<{ p: Page }>("select public.chat_messages($1, $2, $3, $4) as p", [chat, before?.before ?? null, before?.before_id ?? null, limit])))[0].p;
const see = async (viewer: string, chat: string, id: string) => (await page(viewer, chat, undefined, 100)).messages.find((m) => m.id === id);
const list = async (viewer: string, search: string | null = null) =>
  (await db.as(viewer, (q) => q<{ l: Conversation[] }>("select public.my_conversations(null, 30, $1) as l", [search])))[0].l;
const open = async (me: string, friend: string) => (await db.as(me, (q) => q<{ id: string }>("select public.open_conversation($1) as id", [friend])))[0].id;
const call = (user: string, sql: string, params: unknown[]) => db.as(user, (q) => q(`select public.${sql}`, params));
const place = (user: string, bookId: string, percent: number, status = "reading") =>
  db.as(user, (q) =>
    q(
      `insert into public.user_books (book_id, status, progress_percent) values ($1, $2, $3)
       on conflict (user_id, book_id) do update set status = excluded.status, progress_percent = excluded.progress_percent`,
      [bookId, status, percent],
    ),
  );
const befriend = (a: string, b: string) =>
  db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [a, b]);
/** The limit on sending counts the last minute; tests send faster than people do. */
const calm = () => db.admin("update public.messages set created_at = created_at - interval '2 minutes'");

beforeAll(async () => {
  db = await createTestDb();
  [ana, ben, cy, dee, stranger] = await Promise.all(["ana", "ben", "cy", "dee", "stranger"].map((n) => db.createUser(`chat-${n}@example.com`)));
  await befriend(ana, ben);
  await befriend(dee, ana);
  [book, other] = (await db.admin<{ id: string }>("insert into public.books (title) values ('Piranesi'), ('Dune') returning id")).map((r) => r.id);
  club = (await db.as(ana, (q) => q<{ id: string }>("select public.create_club('Night Owls') as id")))[0].id;
  await db.admin("insert into public.club_memberships (club_id, user_id) values ($1, $2), ($1, $3)", [club, ben, cy]);
  await db.admin("insert into public.club_books (club_id, book_id, status, added_by) values ($1, $2, 'current', $3)", [club, book, ana]);
  [{ id: clubChat }] = await db.admin<{ id: string }>("select id from public.conversations where club_id = $1", [club]);
});

afterAll(async () => {
  await db?.close();
});

describe("a club's chat", () => {
  it("is there as soon as the club is, for members only", async () => {
    const id = await send(ana, clubChat, "  Hello everyone  ");
    expect((await see(ben, clubChat, id))?.body).toBe("Hello everyone");
    expect((await list(ben)).map((c) => c.club?.name)).toContain("Night Owls");
    await expect(page(stranger, clubChat)).rejects.toThrow(/not your conversation/);
    await expect(send(stranger, clubChat, "hi")).rejects.toThrow(/not your conversation/);
    expect(await list(stranger)).toEqual([]);
  });

  it("stops for someone who leaves", async () => {
    const gone = await db.createUser("chat-gone@example.com");
    await db.admin("insert into public.club_memberships (club_id, user_id) values ($1, $2)", [club, gone]);
    await page(gone, clubChat);
    await db.admin("delete from public.club_memberships where club_id = $1 and user_id = $2", [club, gone]);
    await expect(page(gone, clubChat)).rejects.toThrow(/not your conversation/);
    expect(await list(gone)).toEqual([]);
  });

  it("is closed to everyone while an admin has it off", async () => {
    await db.as(ana, (q) => q("update public.clubs set chat_on = false where id = $1", [club]));
    await expect(page(ben, clubChat)).rejects.toThrow(/not your conversation/);
    expect(await list(ben)).toEqual([]);
    await db.as(ana, (q) => q("update public.clubs set chat_on = true where id = $1", [club]));
    expect(await list(ben)).toHaveLength(1);
  });

  it("notes the club's news without counting it as unread", async () => {
    await call(ben, "read_conversation($1)", [clubChat]);
    await db.admin("insert into public.meetings (club_id, title, starts_at, timezone, created_by) values ($1, 'Chapter 5', now() + interval '3 days', 'America/New_York', $2)", [club, ana]);
    await db.admin("insert into public.polls (club_id, question, created_by) values ($1, 'Snacks?', $2)", [club, ana]);
    const events = (await page(ben, clubChat)).messages.filter((m) => m.kind === "event").map((m) => m.event?.type);
    expect(events).toEqual(expect.arrayContaining(["meeting", "poll", "book", "joined"]));
    expect((await list(ben))[0].unread).toBe(0);
  });

  it("says when a meeting is now, and that it was canceled", async () => {
    const [{ id }] = await db.admin<{ id: string }>(
      "insert into public.meetings (club_id, title, starts_at, timezone, created_by) values ($1, 'Part two', '2030-01-10T00:00:00Z', 'America/New_York', $2) returning id",
      [club, ana],
    );
    const line = async () => (await page(ben, clubChat)).messages.find((m) => m.event?.title?.startsWith("Part two"))?.event;
    const at = async () => new Date((await line())!.starts_at!).toISOString();
    expect(await at()).toBe("2030-01-10T00:00:00.000Z");

    await db.as(ana, (q) => q("update public.meetings set starts_at = '2030-01-12T01:30:00Z', title = 'Part two and three' where id = $1", [id]));
    expect(await line()).toMatchObject({ type: "meeting", meeting_id: id, title: "Part two and three" });
    expect(await at()).toBe("2030-01-12T01:30:00.000Z");
    // The same in the Messages list, where the line can be the newest thing said.
    expect((await list(ben))[0].last?.event?.title).toBe("Part two and three");

    await db.as(ana, (q) => q("delete from public.meetings where id = $1", [id]));
    // Neither a time nor a page to open is left.
    expect(await line()).toEqual({ type: "meeting", title: "Part two", canceled: true });
  });

  it("lets admins hide a message from everyone else, and nobody else", async () => {
    const id = await send(cy, clubChat, "something rude");
    await expect(call(ben, "hide_message($1, true)", [id])).rejects.toThrow(/only club admins/);
    await call(ana, "hide_message($1, true)", [id]);
    expect(await see(ben, clubChat, id)).toMatchObject({ state: "hidden", body: null });
    expect(await see(cy, clubChat, id)).toMatchObject({ state: "hidden", body: null });
    expect(await see(ana, clubChat, id)).toMatchObject({ state: "open", body: "something rude", hidden: true });
    await expect(call(cy, "edit_message($1, 'something else')", [id])).rejects.toThrow(/admin hid/);
    await call(ana, "hide_message($1, false)", [id]);
    expect((await see(ben, clubChat, id))?.body).toBe("something rude");
  });

  it("leaves out people you blocked, and lets admins see who blocked them", async () => {
    const id = await send(cy, clubChat, "from Cy");
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [ben, cy]);
    expect(await see(ben, clubChat, id)).toBeUndefined();
    expect((await list(ben))[0].last?.id).not.toBe(id);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [cy, ana]);
    expect((await see(ana, clubChat, id))?.body).toBe("from Cy");
    await db.admin("delete from public.blocks");
  });
});

describe("messages between friends", () => {
  it("is one conversation per pair, for friends only", async () => {
    const chat = await open(ana, ben);
    expect(await open(ben, ana)).toBe(chat);
    expect((await list(ben)).some((c) => c.id === chat)).toBe(false); // nothing said yet
    await send(ana, chat, "hi Ben");
    expect((await list(ben)).find((c) => c.id === chat)).toMatchObject({ kind: "friends", unread: 1, writing: "yes", friend: { id: ana } });
    await expect(open(ben, cy)).rejects.toThrow(/only message friends/); // clubmates, not friends
    await expect(open(stranger, ana)).rejects.toThrow(/only message friends/);
    await expect(open(ana, ana)).rejects.toThrow(/pick a friend/);
    await expect(page(dee, chat)).rejects.toThrow(/not your conversation/);
    await expect(send(cy, chat, "hey")).rejects.toThrow(/not your conversation/);
  });

  it("goes quiet for both on a block, and can be read but not written once unfriended", async () => {
    const chat = await open(ana, ben);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [ana, ben]);
    for (const who of [ana, ben]) {
      await expect(page(who, chat)).rejects.toThrow(/not your conversation/);
      expect((await list(who)).some((c) => c.id === chat)).toBe(false);
    }
    await db.admin("delete from public.blocks");
    await db.admin("delete from public.friendships where requester_id = $1 and addressee_id = $2", [ana, ben]);
    expect((await page(ben, chat)).messages.length).toBeGreaterThan(0);
    await expect(send(ben, chat, "still there?")).rejects.toThrow(/only message friends/);
    expect((await list(ben)).find((c) => c.id === chat)?.writing).toBe("not_friends");
    await befriend(ana, ben);
  });

  it("can be turned off for everyone in Settings", async () => {
    const chat = await open(ana, ben);
    const set = (v: string) => db.admin("insert into public.user_settings (user_id, messages_from) values ($1, $2) on conflict (user_id) do update set messages_from = excluded.messages_from", [ben, v]);
    await set("nobody");
    await expect(send(ana, chat, "hi")).rejects.toThrow(/not taking messages/);
    await expect(send(ben, chat, "hi")).rejects.toThrow(/turned messages off/);
    await set("friends");
    await send(ana, chat, "hi again");
  });
});

describe("words you haven't reached", () => {
  it("are withheld until you get there", async () => {
    await place(ana, book, 60);
    await place(ben, book, 20);
    const id = await send(ana, clubChat, "The House floods", { book });
    const covered = await see(ben, clubChat, id);
    expect(covered).toMatchObject({ state: "covered", body: null, percent: 60, can_reveal: false, book: { title: "Piranesi" } });
    expect(JSON.stringify(await page(ben, clubChat))).not.toContain("floods");
    expect(JSON.stringify(await list(ben))).not.toContain("floods");
    await expect(call(ben, "reveal_message($1)", [id])).rejects.toThrow(/have not reached/);
    await expect(call(ben, "react_to_message($1, 'wow', true)", [id])).rejects.toThrow(/have not reached/);
    await expect(send(ben, clubChat, "what?", { reply: id })).rejects.toThrow(/have not reached/);
    // Cy hasn't added the club's book: at the start of it, not free to open.
    expect(await see(cy, clubChat, id)).toMatchObject({ state: "covered", can_reveal: false });
    await place(ben, book, 60);
    expect(await see(ben, clubChat, id)).toMatchObject({ state: "open", body: "The House floods" });
  });

  it("stay withheld in a reply, and in the line it quotes", async () => {
    await calm();
    await place(ben, book, 60);
    const first = await send(ana, clubChat, "Ketterley did it", { book, percent: 55 });
    const reply = await send(ben, clubChat, "I knew it", { reply: first });
    const lower = await send(ben, clubChat, "told you", { reply: first, book, percent: 5 });
    await place(cy, book, 30);
    for (const id of [reply, lower]) {
      const seen = await see(cy, clubChat, id);
      expect(seen).toMatchObject({ state: "covered", body: null, percent: 55, reply: { state: "covered", body: null } });
    }
    expect(JSON.stringify(await page(cy, clubChat))).not.toContain("Ketterley");
    expect((await see(ana, clubChat, reply))?.reply).toMatchObject({ state: "open", body: "Ketterley did it" });
  });

  it("can be opened anyway when you don't have the book", async () => {
    await place(ana, other, 40);
    const chat = await open(ana, ben);
    const id = await send(ana, chat, "Paul rides the worm", { book: other });
    expect(await see(ben, chat, id)).toMatchObject({ state: "covered", body: null, can_reveal: true });
    await call(ben, "reveal_message($1)", [id]);
    expect((await see(ben, chat, id))?.body).toBe("Paul rides the worm");
    // Only for the one who asked.
    await expect(call(stranger, "reveal_message($1)", [id])).rejects.toThrow(/gone/);
  });

  it("can be covered by a reader, and uncovered by the writer", async () => {
    const id = await send(ana, clubChat, "the twist is great");
    await call(ben, "cover_message($1)", [id]);
    expect(await see(cy, clubChat, id)).toMatchObject({ state: "covered", body: null, covered_by_other: true, percent: 60 });
    await expect(call(ben, "uncover_message($1)", [id])).rejects.toThrow(/only the writer/);
    await call(ana, "uncover_message($1)", [id]);
    expect((await see(cy, clubChat, id))?.body).toBe("the twist is great");
  });

  it("never tells a private place in a book", async () => {
    await place(cy, book, 73);
    await db.admin("update public.user_books set private = true where user_id = $1 and book_id = $2", [cy, book]);
    const id = await send(cy, clubChat, "guess where I am");
    await place(ben, book, 60);
    await call(ben, "cover_message($1)", [id]);
    expect((await see(ana, clubChat, id))?.percent).toBe(60); // Ben's own place, not Cy's
    await db.admin("update public.user_books set private = false where user_id = $1 and book_id = $2", [cy, book]);
  });

  it("follow a book when its two entries are joined", async () => {
    const [{ id: double }] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Emma', '{Jane Austen}') returning id");
    const [{ id: kept }] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Emma (Annotated)', '{Jane Austen}') returning id");
    const id = await send(ana, await open(ana, ben), "Mr. Knightley!", { book: double, percent: 90 });
    await db.admin("select app.join_books($1, $2, 'a test')", [kept, double]);
    const [row] = await db.admin<{ book_id: string }>("select book_id from public.messages where id = $1", [id]);
    expect(row.book_id).toBe(kept);
  });
});

describe("sending", () => {
  it("never sends the same message twice", async () => {
    await calm();
    const client = randomUUID();
    const first = await send(ana, clubChat, "once", { client });
    expect(await send(ana, clubChat, "once", { client })).toBe(first);
  });

  it("keeps messages between 1 and 2,000 characters", async () => {
    await expect(send(ana, clubChat, "   ")).rejects.toThrow(/write something/);
    await expect(send(ana, clubChat, "x".repeat(2001))).rejects.toThrow(/under 2,000/);
  });

  it("slows someone down after 30 in a minute", async () => {
    await calm();
    for (let i = 0; i < 30; i++) await send(cy, clubChat, `n${i}`);
    await expect(send(cy, clubChat, "one more")).rejects.toThrow(/a lot of messages/);
    await calm();
    await send(cy, clubChat, "back");
  });

  it("can be edited and taken back by the writer only", async () => {
    await calm();
    const id = await send(ana, clubChat, "teh book");
    await expect(call(ben, "edit_message($1, 'mine now')", [id])).rejects.toThrow(/only the writer/);
    await expect(call(ben, "delete_message($1)", [id])).rejects.toThrow(/only the writer/);
    await call(ana, "edit_message($1, 'the book')", [id]);
    expect((await see(ben, clubChat, id))?.body).toBe("the book");
    const reply = await send(ben, clubChat, "yes", { reply: id });
    await call(ana, "delete_message($1)", [id]);
    expect(await see(ben, clubChat, id)).toMatchObject({ state: "deleted", body: null });
    expect((await see(cy, clubChat, reply))?.reply).toMatchObject({ state: "deleted", body: null });
    expect(await db.admin("select body from public.messages where id = $1", [id])).toEqual([{ body: null }]);
  });

  it("can't get around the rules by writing or reading the tables", async () => {
    const id = await send(ana, clubChat, "plain");
    await expect(db.as(ben, (q) => q("insert into public.messages (conversation_id, author_id, body) values ($1, $2, 'x')", [clubChat, ana]))).rejects.toThrow(/permission denied/);
    await expect(db.as(ana, (q) => q("update public.messages set body = 'x' where id = $1", [id]))).rejects.toThrow(/permission denied/);
    await expect(db.as(ben, (q) => q("select * from public.conversations"))).rejects.toThrow(/permission denied/);
    expect(await db.as(ben, (q) => q("select id from public.messages where author_id <> $1", [ben]))).toEqual([]);
    await expect(db.as(null, (q) => q("select id from public.messages"))).rejects.toThrow(/permission denied/);
    await expect(db.as(null, (q) => q("select public.my_conversations()"))).rejects.toThrow(/permission denied/);
  });

  it("carries reactions", async () => {
    const id = await send(ana, clubChat, "who's in?");
    await call(ben, "react_to_message($1, 'love', true)", [id]);
    await call(ben, "react_to_message($1, 'love', true)", [id]);
    await call(cy, "react_to_message($1, 'love', true)", [id]);
    expect((await see(ben, clubChat, id))?.reactions).toEqual([{ kind: "love", count: 2, mine: true }]);
    await call(ben, "react_to_message($1, 'love', false)", [id]);
    expect((await see(ben, clubChat, id))?.reactions).toEqual([{ kind: "love", count: 1, mine: false }]);
    await expect(call(ben, "react_to_message($1, 'angry', true)", [id])).rejects.toThrow(/message_reactions_kind/);
  });
});

describe("the list, and where you were", () => {
  it("counts what's new until you open it, puts the newest first, and finds by name", async () => {
    await calm();
    const chat = await open(ana, ben);
    await call(ben, "read_conversation($1)", [clubChat]);
    await call(ben, "read_conversation($1)", [chat]);
    await send(ana, clubChat, "one");
    await send(ben, clubChat, "mine");
    await send(ana, clubChat, "two");
    let mine = await list(ben);
    expect(mine[0]).toMatchObject({ id: clubChat, unread: 2, last: { body: "two" } });
    await send(ana, chat, "psst");
    mine = await list(ben);
    expect(mine[0]).toMatchObject({ id: chat, unread: 1 });
    expect((await list(ben, "owl")).map((c) => c.id)).toEqual([clubChat]);
    expect(await list(ben, "%")).toEqual([]);
    await call(ben, "read_conversation($1)", [clubChat]);
    expect((await list(ben)).find((c) => c.id === clubChat)?.unread).toBe(0);
  });

  it("starts a new member with nothing unread", async () => {
    const newbie = await db.createUser("chat-newbie@example.com");
    await db.admin("insert into public.club_memberships (club_id, user_id) values ($1, $2)", [club, newbie]);
    expect((await list(newbie))[0].unread).toBe(0);
  });

  it("pages back without gaps or repeats, even at the same instant", async () => {
    await db.admin("update public.messages set created_at = date_trunc('hour', created_at) where conversation_id = $1", [clubChat]);
    const all = (await page(ana, clubChat, undefined, 100)).messages.map((m) => m.id);
    const got: string[] = [];
    let next: Page["next"] | undefined;
    do {
      const p: Page = await page(ana, clubChat, next, 7);
      got.push(...p.messages.map((m) => m.id));
      next = p.next;
    } while (next);
    expect(got).toEqual(all);
  });

  it("finds a club's chat for its members, and nobody else", async () => {
    const chat = async (who: string) => (await db.as(who, (q) => q<{ c: { id: string } | null }>("select public.club_chat($1) as c", [club])))[0].c;
    expect((await chat(ben))?.id).toBe(clubChat);
    expect(await chat(stranger)).toBeNull();
  });

  it("offers the books a message can be about, with your own place", async () => {
    const header = async (who: string, id: string) =>
      (await db.as(who, (q) => q<{ c: { books: { title: string; percent: number }[] } | null }>("select public.conversation($1) as c", [id])))[0].c;
    expect((await header(ben, clubChat))?.books).toMatchObject([{ title: "Piranesi", percent: 60 }]);
    const mine = (await header(ana, await open(ana, ben)))?.books.map((b) => b.title);
    expect([...(mine ?? [])].sort()).toEqual(["Dune", "Piranesi"]);
    expect(await header(stranger, clubChat)).toBeNull();
  });

  it("remembers a mute", async () => {
    await call(ben, "mute_conversation($1, true)", [clubChat]);
    expect((await list(ben)).find((c) => c.id === clubChat)?.muted).toBe(true);
    expect((await list(ana)).find((c) => c.id === clubChat)?.muted).toBe(false);
  });
});

describe("telling people", () => {
  interface Row { user_id: string; kind: string; data: { snippet?: string | null; actor_name: string }; delivered_at: string | null }
  const rows = (user: string) =>
    db.admin<Row>("select user_id, kind, data, delivered_at from public.notifications where user_id = $1 and app.is_message_kind(kind) and read_at is null order by created_at", [user]);
  const clear = () => db.admin("delete from public.notifications");
  const badges = async (user: string) =>
    (await db.as(user, (q) => q<{ b: { unread: number; messages: number; clubs: Record<string, number> } }>("select public.notification_badges() as b")))[0].b;

  beforeAll(async () => {
    await calm();
    await clear();
    await db.admin("delete from public.conversation_state");
  });

  it("pushes every message from a friend, and keeps one row waiting", async () => {
    const chat = await open(ana, ben);
    await send(ana, chat, "first");
    await db.admin("update public.notifications set delivered_at = now()");
    await send(ana, chat, "second");
    expect(await rows(ben)).toMatchObject([{ kind: "message", data: { snippet: "second" }, delivered_at: null }]);
    expect(await rows(ana)).toEqual([]);
  });

  it("pushes a club's first message until it's opened, and again for a reply to you", async () => {
    await clear();
    const mine = await send(ben, clubChat, "Who's bringing snacks?");
    const hello = await send(ana, clubChat, "hello");
    await db.admin("update public.notifications set delivered_at = now()");
    await send(ana, clubChat, "hello again");
    expect(await rows(ben)).toMatchObject([{ kind: "club_message", data: { snippet: "hello" } }]);
    expect((await rows(ben))[0].delivered_at).not.toBeNull();
    await send(cy, clubChat, "Me!", { reply: mine });
    expect(await rows(ben)).toMatchObject([{ kind: "message_reply", data: { snippet: "Me!" }, delivered_at: null }]);
    await call(ana, "delete_message($1)", [hello]);
    expect(await rows(ben)).toHaveLength(1);
  });

  it("stays out of the bell, and counts conversations on Messages", async () => {
    await clear();
    const chat = await open(ana, ben);
    await send(ana, chat, "a");
    await send(ana, chat, "b");
    await send(ana, clubChat, "c");
    expect(await badges(ben)).toMatchObject({ unread: 0, messages: 2, clubs: {} });
    expect(await db.as(ben, (q) => q("select id from public.notifications"))).toEqual([]);
    await call(ben, "mark_notifications_read()", []);
    await call(ben, "mark_notifications_read_for($1)", [club]);
    expect((await badges(ben)).messages).toBe(2);
    await call(ben, "read_conversation($1)", [chat]);
    expect((await badges(ben)).messages).toBe(1);
  });

  it("says nothing for a muted conversation, or across a block", async () => {
    await clear();
    await call(ben, "mute_conversation($1, true)", [clubChat]);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [cy, ana]);
    await send(ana, clubChat, "anyone?");
    expect(await rows(ben)).toEqual([]);
    expect(await rows(cy)).toEqual([]);
    await db.admin("delete from public.blocks");
    await call(ben, "mute_conversation($1, false)", [clubChat]);
  });

  it("never carries words about a book, or words that were taken back", async () => {
    await clear();
    const chat = await open(ana, ben);
    await send(ana, chat, "Paul wins", { book: other });
    expect((await rows(ben))[0].data.snippet).toBeNull();
    for (const undo of ["edit_message($1, 'better')", "delete_message($1)"]) {
      const id = await send(ana, chat, "oops");
      await call(ana, undo, [id]);
      expect(JSON.stringify(await rows(ben))).not.toContain("oops");
    }
    await clear();
    const id = await send(ana, clubChat, "the twist");
    await call(ben, "cover_message($1)", [id]);
    expect(JSON.stringify([await rows(ben), await rows(cy)])).not.toContain("twist");
  });

  it("keeps a message's words only until its push is read or too old to send", async () => {
    await clear();
    const chat = await open(ana, ben);
    const kept = async () => (await db.admin("select data ? 'snippet' as words from public.notifications where user_id = $1 and group_key = $2", [ben, `chat:${chat}`])).map((r) => r.words);
    await send(ana, chat, "read soon");
    expect(await kept()).toEqual([true]);
    await call(ben, "read_conversation($1)", [chat]);
    expect(await kept()).toEqual([false]);
    await clear();
    await send(ana, chat, "never opened");
    await db.admin("select app.clear_message_copies()");
    expect(await kept()).toEqual([true]);
    await db.admin("update public.notifications set created_at = now() - interval '3 days' where user_id = $1", [ben]);
    await db.admin("select app.clear_message_copies()");
    expect(await kept()).toEqual([false]);
  });

  it("forgets what was waiting when you can't open the conversation any more", async () => {
    await clear();
    await calm();
    const chat = await open(ana, ben);
    await send(ana, chat, "hi");
    await send(ana, clubChat, "hi all");
    expect(await rows(ben)).toHaveLength(2);
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [ben, ana]);
    expect(await rows(ben)).toHaveLength(1);
    await db.admin("delete from public.blocks");
    await befriend(ana, ben); // a block ends the friendship
    await db.as(ana, (q) => q("update public.clubs set chat_on = false where id = $1", [club]));
    expect(await rows(ben)).toEqual([]);
    await db.as(ana, (q) => q("update public.clubs set chat_on = true where id = $1", [club]));
  });

  it("pushes only to apps that have messages", async () => {
    await clear();
    for (const [token, version] of [["a", "1.2.1 (21)"], ["b", "1.3.0 (30)"], ["c", null], ["d", "1.10 (4)"], ["e", "? (?)"]] as const)
      await call(ben, "register_push_device($1, 'production', $2)", [token.repeat(64), version]);
    // Every Android app there has been has them.
    await call(ben, "register_push_device($1, 'production', $2, 'android')", ["Zz-an_Android:phone", "0.1 (1)"]);
    await send(ana, await open(ana, ben), "psst");
    const claimed = await db.asServer((q) => q<{ notification: { user_id: string }; devices: { token: string; platform: string; environment: string }[] }>("select notification, devices from public.claim_notification_deliveries(50)"));
    const devices = claimed.find((c) => c.notification.user_id === ben)?.devices ?? [];
    expect(devices.map((d) => `${d.platform} ${d.token[0]}`).sort()).toEqual(["android Z", "ios b", "ios d"]);
    expect(devices.every((d) => d.environment === "production")).toBe(true);
  });

  it("signals the people in the conversation, privately and without a word of it", async () => {
    for (const who of [ana, ben, cy, dee]) await badges(who); // they've been here lately
    const chat = await open(ana, ben);
    await db.admin("delete from realtime.messages");
    const id = await send(ana, chat, "secret");
    const sent = await db.admin<{ topic: string; private: boolean; payload: unknown }>("select topic, private, payload from realtime.messages order by topic");
    expect(sent.map((s) => s.topic).sort()).toEqual([`inbox:${ana}`, `inbox:${ben}`].sort());
    expect(sent.every((s) => s.private)).toBe(true);
    expect(JSON.stringify(sent)).not.toMatch(/secret/);
    await db.admin("delete from realtime.messages");
    await call(ben, "react_to_message($1, 'love', true)", [id]);
    expect(await db.admin("select 1 from realtime.messages")).toHaveLength(2);
    const hears = (who: string, topic: string) =>
      db.as(who, async (q) => {
        await q("select set_config('realtime.topic', $1, true)", [topic]);
        return (await q("select 1 from realtime.messages")).length > 0;
      });
    expect(await hears(ben, `inbox:${ben}`)).toBe(true);
    expect(await hears(cy, `inbox:${ben}`)).toBe(false);
  });

  it("signals the club when a meeting moves or is canceled, not when its notes change", async () => {
    const [{ id }] = await db.admin<{ id: string }>(
      "insert into public.meetings (club_id, title, starts_at, timezone, created_by) values ($1, 'Part four', now() + interval '3 days', 'UTC', $2) returning id",
      [club, ana],
    );
    const heard = async (sql: string) => {
      await db.admin("delete from realtime.messages");
      await db.as(ana, (q) => q(sql, [id]));
      return (await db.admin<{ topic: string }>("select topic from realtime.messages")).map((r) => r.topic).sort();
    };
    const everyone = [ana, ben, cy].map((who) => `inbox:${who}`).sort();
    expect(await heard("update public.meetings set notes = 'Bring snacks' where id = $1")).toEqual([]);
    expect(await heard("update public.meetings set starts_at = starts_at + interval '1 day' where id = $1")).toEqual(everyone);
    expect(await heard("delete from public.meetings where id = $1")).toEqual(everyone);
  });
});

describe("reporting a message", () => {
  let operator: string;
  const report = (who: string, id: string) =>
    db.as(who, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('message', $1, 'harassment')", [id]));
  const inbox = () =>
    db.as(operator, (q) => q<{ id: string; subject_id: string; content: string; content_gone: boolean; target_user_id: string }>("select * from public.operator_reports()"));

  beforeAll(async () => {
    await calm();
    operator = await db.createUser("chat-op@example.com");
    await db.admin("insert into app.operators (user_id) values ($1)", [operator]);
  });

  it("keeps what was said and what came before it, even after the writer takes it back", async () => {
    const chat = await open(ana, ben);
    await send(ben, chat, "please stop");
    const id = await send(ana, chat, "you are awful");
    await report(ben, id);
    await call(ana, "delete_message($1)", [id]);
    const [row] = await inbox();
    expect(row).toMatchObject({ subject_id: id, content_gone: true, target_user_id: ana });
    expect(row.content).toMatch(/^you are awful\n\nJust before it:\n/);
    expect(row.content).toContain("please stop");
    expect(await db.as(ana, (q) => q("select public.my_conversations()"))).toBeTruthy();
    await expect(db.as(ben, (q) => q("select * from app.report_messages"))).rejects.toThrow(/permission denied/);
  });

  it("lets the kept words go 90 days after the report is settled", async () => {
    const chat = await open(ana, ben);
    const id = await send(ana, chat, "kept for a while");
    await report(ben, id);
    const kept = async () => (await db.admin<{ n: number }>("select count(*)::int as n from app.report_messages where message_id = $1 and report_id in (select id from public.reports where subject_id = $1)", [id]))[0].n;
    const settle = async (days: number) => {
      await db.admin("update public.reports set status = 'actioned', resolved_at = now() - make_interval(days => $2) where subject_id = $1", [id, days]);
      await db.admin("select app.clear_message_copies()");
    };
    await db.admin("select app.clear_message_copies()");
    expect(await kept()).toBe(1);
    await settle(89);
    expect(await kept()).toBe(1);
    await settle(91);
    expect(await kept()).toBe(0);
  });

  it("is only for a message you can read, written by someone else", async () => {
    const chat = await open(ana, ben);
    const id = await send(ana, chat, "private");
    const covered = await send(ana, clubChat, "ending", { book, percent: 99 });
    await expect(report(stranger, id)).rejects.toThrow(/unknown message/);
    await expect(report(ana, id)).rejects.toThrow(/unknown message/);
    await expect(report(ben, covered)).rejects.toThrow(/unknown message/);
  });

  it("reaches a club's admins too, for its chat only", async () => {
    const id = await send(cy, clubChat, "nasty words");
    await report(ben, id);
    const seen = await db.as(ana, (q) => q<{ body: string }>("select body from public.club_message_reports($1)", [club]));
    expect(seen.map((s) => s.body)).toEqual(["nasty words"]);
    await expect(db.as(ben, (q) => q("select * from public.club_message_reports($1)", [club]))).rejects.toThrow(/only club admins/);
  });

  it("lets operators take the message down", async () => {
    const id = await send(cy, clubChat, "worse words");
    await report(ben, id);
    const row = (await inbox()).find((r) => r.subject_id === id)!;
    await call(operator, "operator_resolve_report($1, 'remove')", [row.id]);
    expect(await see(ana, clubChat, id)).toMatchObject({ state: "deleted", body: null });
  });
});
