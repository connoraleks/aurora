import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/**
 * Shelves worth sharing: a shelf has a page whoever may see it can open, with their own place
 * in each book; its owner numbers it, writes notes, picks who sees it and shares it once;
 * friends cheer it, answer under it, keep a copy, take its books and suggest more.
 */

let db: TestDb;
let priya: string; // the shelf's owner
let sam: string; // Priya's friend
let jo: string; // Priya's friend too
let maya: string; // Priya's clubmate, not her friend
let stranger: string; // nobody to Priya
let pat: string; // shares their library with everyone, and is nobody's friend
let operator: string;
let shelf: string;
const books: Record<string, string> = {};
const copies: Record<string, string> = {};

interface Entry {
  entry_id: string | null;
  book: { id: string; title: string };
  note: string | null;
  suggested_by: { id: string; display_name: string } | null;
  mine: { status: string; percent: number } | null;
}
interface Page {
  id: string;
  name: string;
  description: string | null;
  numbered: boolean;
  visibility: string;
  shared_at?: string | null;
  owner: { id: string; display_name: string } | null;
  count: number;
  my_read: number | null;
  missing: number | null;
  books: Entry[];
  viewer: "owner" | "friend" | "link" | "guest";
  copied_from: { owner: { id: string } | null; shelf: { id: string; name: string } | null } | null;
  cheers?: { emoji: string; from_user: string }[];
  reply_count?: number;
  last_reply?: { author_id: string; body: string } | null;
  can_answer?: boolean;
  replies?: { id: string; author: { id: string } | null; body: string }[];
  suggestions?: { id: string; from: { id: string } | null; book: { id: string; title: string }; note: string | null }[];
  copies?: { count: number; latest_name: string | null };
}

const upsertBook = (title: string) => db.as(priya, async (q) => (await q<{ id: string }>("select public.upsert_book($1, '{Shelf Author}') as id", [title]))[0].id);
const shelve = (user: string, bookId: string, status: string, percent = 0) =>
  db.as(user, async (q) => (await q<{ id: string }>("insert into public.user_books (book_id, status, progress_percent) values ($1, $2, $3) returning id", [bookId, status, percent]))[0].id);
const page = (viewer: string | null, id = shelf) => db.as(viewer, async (q) => (await q<{ p: Page | null }>("select public.shelf_page($1) as p", [id]))[0].p);
const feed = (viewer: string, users: string[]) => db.as(viewer, async (q) => (await q<{ card: Page }>("select f as card from public.shelf_feed($1) f", [users])).map((r) => r.card));
const titles = (p: Page | null) => p?.books.map((b) => b.book.title);
const reply = (author: string, body: string, id = shelf) =>
  db.as(author, async (q) => (await q<{ id: string }>("insert into public.shelf_replies (collection_id, body) values ($1, $2) returning id", [id, body]))[0].id);
const suggest = (from: string, bookId: string, note: string | null = null, id = shelf) =>
  db.as(from, async (q) => (await q<{ id: string }>("insert into public.shelf_suggestions (collection_id, book_id, note) values ($1, $2, $3) returning id", [id, bookId, note]))[0].id);
const notes = (user: string, kind: string) =>
  db.as(user, (q) => q<{ data: Record<string, unknown>; subject_id: string }>("select data, subject_id from public.notifications where kind = $1 order by updated_at", [kind]));
const setShelf = (fields: string, id = shelf) => db.as(priya, (q) => q(`update public.collections set ${fields} where id = $1`, [id]));

beforeAll(async () => {
  db = await createTestDb();
  priya = await db.createUser("sh-priya@example.com");
  sam = await db.createUser("sh-sam@example.com");
  jo = await db.createUser("sh-jo@example.com");
  maya = await db.createUser("sh-maya@example.com");
  stranger = await db.createUser("sh-stranger@example.com");
  pat = await db.createUser("sh-pat@example.com");
  operator = await db.createUser("sh-op@example.com");
  for (const [id, name] of [[priya, "Priya"], [sam, "Sam"], [jo, "Jo"], [maya, "Maya"], [stranger, "Stranger"], [pat, "Pat"]]) {
    await db.admin("update public.profiles set display_name = $2 where id = $1", [id, name]);
  }
  await db.admin("insert into app.operators (user_id) values ($1)", [operator]);
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted')", [priya, sam, jo]);
  const club = await db.as(priya, async (q) => (await q<{ id: string }>("select public.create_club('Shelf Club') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [club, maya]);
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone')", [pat]);

  for (const title of ["Legends & Lattes", "The House in the Cerulean Sea", "Howl's Moving Castle", "A Secret Kept", "The Goblin Emperor", "Nettle & Bone"]) {
    books[title] = await upsertBook(title);
  }
  // Priya's shelf: three books friends can see, in this order, and one she keeps private.
  shelf = await db.as(priya, async (q) => (await q<{ id: string }>("insert into public.collections (name, description) values ('Cozy fantasy for beginners', 'Low stakes, warm people and a pot of tea.') returning id"))[0].id);
  let position = 0;
  for (const title of ["Legends & Lattes", "The House in the Cerulean Sea", "A Secret Kept", "Howl's Moving Castle"]) {
    copies[title] = await shelve(priya, books[title], "finished", 100);
    await db.as(priya, (q) => q("insert into public.collection_books (collection_id, user_book_id, position) values ($1, $2, $3)", [shelf, copies[title], ++position]));
  }
  await db.as(priya, (q) => q("update public.user_books set private = true where id = $1", [copies["A Secret Kept"]]));
  // Sam has read the first, is partway through the second, and has none of the rest.
  await shelve(sam, books["Legends & Lattes"], "finished", 100);
  await shelve(sam, books["The House in the Cerulean Sea"], "reading", 41.7);
});

afterAll(async () => {
  await db?.close();
});

describe("a shelf's own page", () => {
  it("shows its owner every book, and a friend all but the private one, with their own place in each", async () => {
    const own = (await page(priya))!;
    expect(own.viewer).toBe("owner");
    expect(titles(own)).toEqual(["Legends & Lattes", "The House in the Cerulean Sea", "A Secret Kept", "Howl's Moving Castle"]);
    expect(own.books.every((b) => b.entry_id)).toBe(true);
    expect(own.my_read).toBeNull();

    const friend = (await page(sam))!;
    expect(friend.viewer).toBe("friend");
    expect(friend).toMatchObject({ name: "Cozy fantasy for beginners", count: 3, my_read: 1, missing: 1, can_answer: true });
    expect(friend.owner).toMatchObject({ id: priya, display_name: "Priya" });
    expect(titles(friend)).toEqual(["Legends & Lattes", "The House in the Cerulean Sea", "Howl's Moving Castle"]);
    expect(friend.books.map((b) => b.mine)).toEqual([{ status: "finished", percent: 100 }, { status: "reading", percent: 41 }, null]);
    expect(friend.books.every((b) => b.entry_id === null)).toBe(true);
    expect(JSON.stringify(friend)).not.toContain("A Secret Kept");
  });

  it("marks a book you have in another edition", async () => {
    const [{ id: edition }] = await db.admin<{ id: string }>("insert into public.books (title, authors) select title, authors from public.books where id = $1 returning id", [books["Howl's Moving Castle"]]);
    const mine = await shelve(sam, edition, "want_to_read");
    expect(await page(sam)).toMatchObject({ my_read: 1, missing: 0, books: [{}, {}, { mine: { status: "want_to_read", percent: 0 } }] });
    await db.admin("delete from public.user_books where id = $1", [mine]);
    await db.admin("delete from public.books where id = $1", [edition]);
  });

  it("opens for a clubmate, for an open library's visitors never to answer, and for nobody else", async () => {
    expect((await page(maya))!.can_answer).toBe(true);
    expect(await page(stranger)).toBeNull();
    expect(await page(null)).toBeNull();
    // Pat's library is open to everyone: Sam may read Pat's shelf but isn't one of Pat's people.
    const open = await db.as(pat, async (q) => {
      const [c] = await q<{ id: string }>("insert into public.collections (name) values ('Open shelf') returning id");
      const [ub] = await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'want_to_read') returning id", [books["Nettle & Bone"]]);
      await q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [c.id, ub.id]);
      return c.id;
    });
    const seen = (await page(sam, open))!;
    expect(seen).toMatchObject({ viewer: "friend", can_answer: false });
    await expect(reply(sam, "Hello", open)).rejects.toThrow(/shelf not found/);
    await expect(suggest(sam, books["The Goblin Emperor"], null, open)).rejects.toThrow(/shelf not found/);
  });

  it("carries the notes and the numbering its owner set", async () => {
    await db.as(priya, (q) => q("update public.collection_books set note = '  The one that started it.  ' where collection_id = $1 and user_book_id = $2", [shelf, copies["Legends & Lattes"]]));
    await setShelf("numbered = true");
    const friend = (await page(sam))!;
    expect(friend.numbered).toBe(true);
    expect(friend.books[0].note).toBe("The one that started it.");
    // Only the owner writes on their shelf.
    await db.as(sam, (q) => q("update public.collection_books set note = 'Mine now' where collection_id = $1", [shelf]));
    await db.as(sam, (q) => q("update public.collections set numbered = false where id = $1", [shelf]));
    expect((await page(sam))!).toMatchObject({ numbered: true });
    expect((await page(sam))!.books[0].note).toBe("The one that started it.");
    await expect(db.as(priya, (q) => q("update public.collection_books set note = $2 where collection_id = $1", [shelf, "x".repeat(281)]))).rejects.toThrow(/collection_books_note/);
  });
});

describe("who can see a shelf", () => {
  it("only its owner when it is set to Only me, wherever a shelf shows", async () => {
    await setShelf("visibility = 'private'");
    expect(await page(sam)).toBeNull();
    expect(await db.as(sam, (q) => q("select 1 from public.collections where id = $1", [shelf]))).toHaveLength(0);
    expect(await db.as(sam, (q) => q("select 1 from public.collection_books where collection_id = $1", [shelf]))).toHaveLength(0);
    await expect(db.as(sam, (q) => q("insert into public.cheers (collection_id, emoji) values ($1, 'clap')", [shelf]))).rejects.toThrow(/progress not found/);
    await expect(reply(sam, "Hello")).rejects.toThrow(/shelf not found/);
    await expect(suggest(sam, books["The Goblin Emperor"])).rejects.toThrow(/shelf not found/);
    await expect(setShelf("shared_at = now()")).rejects.toThrow(/shelf_private/);
    expect((await page(priya))!.viewer).toBe("owner");

    // Featured on her profile, it shows there to her alone.
    await db.admin("insert into public.profile_pages (user_id, featured_collection_id) values ($1, $2) on conflict (user_id) do update set featured_collection_id = excluded.featured_collection_id", [priya, shelf]);
    const space = (viewer: string) => db.as(viewer, async (q) => (await q<{ s: { featured_shelf: { id: string } | null } }>("select public.profile_space($1) as s", [priya]))[0].s);
    expect((await space(priya)).featured_shelf?.id).toBe(shelf);
    expect((await space(sam)).featured_shelf).toBeNull();
    await setShelf("visibility = 'library'");
    expect((await space(sam)).featured_shelf?.id).toBe(shelf);
    await db.admin("update public.profile_pages set featured_collection_id = null where user_id = $1", [priya]);
  });

  it("anyone with the link when it is set so: the books and notes, and nothing else", async () => {
    await setShelf("visibility = 'link'");
    const signedIn = (await page(stranger))!;
    expect(signedIn.viewer).toBe("link");
    expect(titles(signedIn)).toEqual(["Legends & Lattes", "The House in the Cerulean Sea", "Howl's Moving Castle"]);
    expect(signedIn.books[0].note).toBe("The one that started it.");
    expect(signedIn).toMatchObject({ my_read: 0, missing: 3 });
    for (const key of ["cheers", "replies", "reply_count", "last_reply", "suggestions", "shared_at", "can_answer", "copies"]) expect(signedIn).not.toHaveProperty(key);

    const guest = (await page(null))!;
    expect(guest.viewer).toBe("guest");
    expect(guest.owner).toMatchObject({ display_name: "Priya" });
    expect(titles(guest)).toEqual(titles(signedIn));
    expect(guest.my_read).toBeNull();
    expect(guest.books.every((b) => b.mine === null && b.entry_id === null && b.suggested_by === null)).toBe(true);
    for (const key of ["cheers", "replies", "suggestions", "shared_at"]) expect(guest).not.toHaveProperty(key);
    expect(JSON.stringify(guest)).not.toContain("A Secret Kept");

    // A link opens the page; it doesn't make you one of her people, or show the shelf in her library.
    await expect(reply(stranger, "Hello")).rejects.toThrow(/shelf not found/);
    await expect(db.as(stranger, (q) => q("insert into public.cheers (collection_id, emoji) values ($1, 'clap')", [shelf]))).rejects.toThrow(/progress not found/);
    expect(await db.as(stranger, (q) => q("select 1 from public.collections where id = $1", [shelf]))).toHaveLength(0);

    // Never across a block.
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [priya, stranger]);
    expect(await page(stranger)).toBeNull();
    await db.admin("delete from public.blocks where blocker_id = $1", [priya]);
    await setShelf("visibility = 'library'");
    expect(await page(null)).toBeNull();
  });
});

describe("sharing with friends", () => {
  it("needs a book others can see, happens once, and can't be moved", async () => {
    expect(await feed(sam, [priya])).toHaveLength(0);
    const empty = await db.as(priya, async (q) => (await q<{ id: string }>("insert into public.collections (name, shared_at) values ('Nothing yet', now()) returning id"))[0].id);
    // A new shelf never arrives shared.
    expect((await db.admin<{ at: string | null }>("select shared_at::text as at from public.collections where id = $1", [empty]))[0].at).toBeNull();
    await expect(setShelf("shared_at = now()", empty)).rejects.toThrow(/shelf_empty/);
    await db.as(priya, (q) => q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [empty, copies["A Secret Kept"]]));
    await expect(setShelf("shared_at = now()", empty)).rejects.toThrow(/shelf_empty/);
    await db.admin("delete from public.collections where id = $1", [empty]);

    await setShelf("shared_at = '2001-01-01'");
    const [first] = await db.admin<{ at: string; fresh: boolean }>("select shared_at::text as at, shared_at > now() - interval '1 minute' as fresh from public.collections where id = $1", [shelf]);
    expect(first.fresh).toBe(true);
    await setShelf("shared_at = now() + interval '1 day'");
    await setShelf("shared_at = null");
    expect((await db.admin<{ at: string }>("select shared_at::text as at from public.collections where id = $1", [shelf]))[0].at).toBe(first.at);
  });

  it("puts it in friends' Activity with its first books, and nobody else's", async () => {
    const [card] = await feed(sam, [priya]);
    expect(card).toMatchObject({ id: shelf, name: "Cozy fantasy for beginners", count: 3, my_read: 1, viewer: "friend", reply_count: 0 });
    expect(card.owner).toMatchObject({ id: priya });
    expect(titles(card)).toEqual(["Legends & Lattes", "The House in the Cerulean Sea", "Howl's Moving Castle"]);
    expect(card.cheers).toEqual([]);
    expect(await feed(priya, [priya])).toHaveLength(0);
    expect(await feed(stranger, [priya])).toHaveLength(0);
    await setShelf("visibility = 'private'");
    expect(await feed(sam, [priya])).toHaveLength(0);
    await setShelf("visibility = 'library'");
    expect(await feed(sam, [priya])).toHaveLength(1);
  });
});

describe("cheers on a shelf", () => {
  it("come from people who may see it, never its owner, and tell her which shelf", async () => {
    const [given] = await db.as(sam, (q) => q<{ to_user: string }>("insert into public.cheers (collection_id, emoji) values ($1, 'clap') returning to_user", [shelf]));
    expect(given.to_user).toBe(priya);
    await db.as(jo, (q) => q("insert into public.cheers (collection_id, emoji) values ($1, 'fire')", [shelf]));
    await expect(db.as(sam, (q) => q("insert into public.cheers (collection_id, emoji) values ($1, 'clap')", [shelf]))).rejects.toThrow(/cheers_shelf_unique/);
    await expect(db.as(priya, (q) => q("insert into public.cheers (collection_id, emoji) values ($1, 'clap')", [shelf]))).rejects.toThrow(/your own/);
    await expect(db.as(stranger, (q) => q("insert into public.cheers (collection_id, emoji) values ($1, 'clap')", [shelf]))).rejects.toThrow(/progress not found/);
    expect((await page(jo))!.cheers).toEqual(expect.arrayContaining([{ emoji: "clap", from_user: sam }, { emoji: "fire", from_user: jo }]));
    expect((await notes(priya, "cheer")).at(-1)!.data).toMatchObject({ collection_id: shelf, shelf_name: "Cozy fantasy for beginners", emoji: "fire" });
    await db.as(jo, (q) => q("delete from public.cheers where collection_id = $1 and emoji = 'fire' and from_user = auth.uid()", [shelf]));
    expect((await page(sam))!.cheers).toEqual([{ emoji: "clap", from_user: sam }]);
  });
});

describe("replies under a shelf", () => {
  it("are written by her people, read by whoever sees the shelf, and told to her and to earlier writers", async () => {
    const first = await reply(sam, "  No Goblin Emperor? I'm suggesting it.  ");
    await expect(reply(stranger, "Hello")).rejects.toThrow(/shelf not found/);
    let toPriya = await notes(priya, "shelf_reply");
    expect(toPriya).toHaveLength(1);
    expect(toPriya[0]).toMatchObject({ subject_id: shelf });
    expect(toPriya[0].data).toMatchObject({ actor_name: "Sam", shelf_name: "Cozy fantasy for beginners", yours: true, snippet: "No Goblin Emperor? I'm suggesting it.", reply_id: first });

    await reply(priya, "Good call.");
    expect((await notes(sam, "shelf_reply"))[0].data).toMatchObject({ actor_name: "Priya", owner_name: "Priya", yours: false });
    // She isn't told of her own.
    expect(await notes(priya, "shelf_reply")).toHaveLength(1);

    const seen = (await page(maya))!;
    expect(seen.reply_count).toBe(2);
    expect(seen.replies!.map((r) => r.body)).toEqual(["No Goblin Emperor? I'm suggesting it.", "Good call."]);
    expect(seen.last_reply).toMatchObject({ author_id: priya, body: "Good call." });
    expect((await feed(sam, [priya]))[0]).toMatchObject({ reply_count: 2 });
    expect(await db.as(stranger, (q) => q("select 1 from public.shelf_replies where collection_id = $1", [shelf]))).toHaveLength(0);
    expect(await db.as(jo, (q) => q("select 1 from public.shelf_replies where collection_id = $1", [shelf]))).toHaveLength(2);
    toPriya = await notes(priya, "shelf_reply");
    expect(toPriya).toHaveLength(1);
  });

  it("go when their writer or the shelf's owner removes them, and across a block", async () => {
    const mine = await reply(jo, "Half of these are on my list already.");
    // Not somebody else's.
    await db.as(sam, (q) => q("delete from public.shelf_replies where id = $1", [mine]));
    expect((await page(sam))!.reply_count).toBe(3);
    await db.as(priya, (q) => q("delete from public.shelf_replies where id = $1", [mine]));
    expect((await page(sam))!.reply_count).toBe(2);

    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [maya, sam]);
    const seen = (await page(maya))!;
    expect(seen.replies!.map((r) => r.body)).toEqual(["Good call."]);
    expect(seen.reply_count).toBe(1);
    expect(await db.as(maya, (q) => q("select 1 from public.shelf_replies where collection_id = $1", [shelf]))).toHaveLength(1);
    await db.admin("delete from public.blocks where blocker_id = $1", [maya]);
    await expect(db.as(sam, (q) => q("insert into public.shelf_replies (collection_id, body) values ($1, $2)", [shelf, "x".repeat(1001)]))).rejects.toThrow(/shelf_replies_body_length/);
  });
});

describe("suggesting a book", () => {
  let suggestion: string;

  it("is for a friend's shelf, once a book, and not one already on it", async () => {
    suggestion = await suggest(sam, books["The Goblin Emperor"], "  All kindness and court gossip.  ");
    await expect(suggest(sam, books["The Goblin Emperor"])).rejects.toThrow(/shelf_suggestions_once/);
    await expect(suggest(sam, books["Legends & Lattes"])).rejects.toThrow(/shelf_suggestion_on_shelf/);
    await expect(suggest(priya, books["Nettle & Bone"])).rejects.toThrow(/shelf not found/);
    await expect(suggest(stranger, books["Nettle & Bone"])).rejects.toThrow(/shelf not found/);
    const told = await notes(priya, "shelf_suggestion");
    expect(told).toHaveLength(1);
    expect(told[0].data).toMatchObject({ actor_name: "Sam", shelf_name: "Cozy fantasy for beginners", book_title: "The Goblin Emperor", snippet: "All kindness and court gossip.", suggestion_id: suggestion });

    // Her private book is on it, but a friend can't be told so.
    const hidden = await suggest(jo, books["A Secret Kept"]);
    await db.as(jo, (q) => q("delete from public.shelf_suggestions where id = $1", [hidden]));
  });

  it("waits where its owner and the friend who made it can see it, and nobody else", async () => {
    await suggest(jo, books["Nettle & Bone"]);
    expect((await page(priya))!.suggestions!.map((s) => [s.from?.id, s.book.title])).toEqual([[sam, "The Goblin Emperor"], [jo, "Nettle & Bone"]]);
    expect((await page(sam))!.suggestions!.map((s) => s.book.title)).toEqual(["The Goblin Emperor"]);
    expect((await page(maya))!.suggestions).toEqual([]);
    expect(await db.as(maya, (q) => q("select 1 from public.shelf_suggestions"))).toHaveLength(0);
    expect(await db.as(jo, (q) => q("select 1 from public.shelf_suggestions"))).toHaveLength(1);
  });

  it("joins the shelf when its owner says yes, with the friend's reason and name on it", async () => {
    await expect(db.as(sam, (q) => q("select public.decide_shelf_suggestion($1, true)", [suggestion]))).rejects.toThrow(/suggestion not found/);
    await db.as(sam, (q) => q("update public.shelf_suggestions set status = 'accepted' where id = $1", [suggestion]));
    expect((await page(priya))!.suggestions).toHaveLength(2);

    await db.as(priya, (q) => q("select public.decide_shelf_suggestion($1, true)", [suggestion]));
    const own = (await page(priya))!;
    expect(titles(own)).toEqual(["Legends & Lattes", "The House in the Cerulean Sea", "A Secret Kept", "Howl's Moving Castle", "The Goblin Emperor"]);
    expect(own.suggestions!.map((s) => s.book.title)).toEqual(["Nettle & Bone"]);
    // New to her library, so it went on her Want to read.
    const [copy] = await db.admin<{ status: string }>("select status::text from public.user_books where user_id = $1 and book_id = $2", [priya, books["The Goblin Emperor"]]);
    expect(copy.status).toBe("want_to_read");
    const added = (await page(jo))!.books.at(-1)!;
    expect(added).toMatchObject({ note: "All kindness and court gossip.", suggested_by: { id: sam, display_name: "Sam" } });
    expect((await page(sam))!.suggestions).toEqual([]);
    // Numbered 4 for friends (her private book isn't counted).
    const [told] = await notes(sam, "shelf_suggestion_added");
    expect(told.data).toMatchObject({ actor_name: "Priya", shelf_name: "Cozy fantasy for beginners", book_title: "The Goblin Emperor", number: 4 });
    await expect(db.as(priya, (q) => q("select public.decide_shelf_suggestion($1, false)", [suggestion]))).rejects.toThrow(/suggestion not found/);
    await expect(db.as(priya, (q) => q("update public.shelf_suggestions set status = 'declined' where id = $1", [suggestion]))).rejects.toThrow(/already answered/);
  });

  it("stays off when she says no, quietly, and a name can't be put on a book by hand", async () => {
    const [waiting] = (await page(priya))!.suggestions!;
    await db.as(priya, (q) => q("select public.decide_shelf_suggestion($1, false)", [waiting.id]));
    expect((await page(priya))!.suggestions).toEqual([]);
    expect(titles(await page(priya))).not.toContain("Nettle & Bone");
    expect(await notes(jo, "shelf_suggestion_added")).toHaveLength(0);
    await expect(suggest(jo, books["Nettle & Bone"])).rejects.toThrow(/shelf_suggestions_once/);
    // A yes to a book she keeps private is hers alone to see: Jo hears nothing, as with a no.
    const hidden = await suggest(jo, books["A Secret Kept"]);
    await db.as(priya, (q) => q("select public.decide_shelf_suggestion($1, true)", [hidden]));
    expect(await notes(jo, "shelf_suggestion_added")).toHaveLength(0);
    expect(titles(await page(jo))).not.toContain("A Secret Kept");
    // Maya suggested nothing: her name doesn't stick.
    await db.as(priya, (q) => q("update public.collection_books set suggested_by = $3 where collection_id = $1 and user_book_id = $2", [shelf, copies["Legends & Lattes"], maya]));
    expect((await page(sam))!.books[0].suggested_by).toBeNull();
  });

  it("takes its news back when it is withdrawn before it was read", async () => {
    await db.admin("update public.notifications set read_at = now() where user_id = $1 and kind = 'shelf_suggestion'", [priya]);
    const id = await suggest(maya, books["Nettle & Bone"]);
    expect((await notes(priya, "shelf_suggestion")).filter((n) => n.data.suggestion_id === id)).toHaveLength(1);
    await db.as(maya, (q) => q("delete from public.shelf_suggestions where id = $1", [id]));
    expect((await notes(priya, "shelf_suggestion")).filter((n) => n.data.suggestion_id === id)).toHaveLength(0);
  });
});

describe("taking a shelf's books", () => {
  it("puts the ones you don't have on your Want to read, once", async () => {
    // Sam has two of the four he can see.
    expect((await page(sam))!.missing).toBe(2);
    const [{ n }] = await db.as(sam, (q) => q<{ n: number }>("select public.add_shelf_to_list($1) as n", [shelf]));
    expect(n).toBe(2);
    const mine = await db.admin<{ title: string; status: string }>("select b.title, ub.status::text from public.user_books ub join public.books b on b.id = ub.book_id where ub.user_id = $1 order by b.title", [sam]);
    expect(mine).toEqual([
      { title: "Howl's Moving Castle", status: "want_to_read" },
      { title: "Legends & Lattes", status: "finished" },
      { title: "The Goblin Emperor", status: "want_to_read" },
      { title: "The House in the Cerulean Sea", status: "reading" },
    ]);
    expect((await db.as(sam, (q) => q<{ n: number }>("select public.add_shelf_to_list($1) as n", [shelf])))[0].n).toBe(0);
    expect((await page(sam))!).toMatchObject({ missing: 0, my_read: 1 });
    // Not a shelf you can't open, and not your own.
    expect((await db.as(stranger, (q) => q<{ n: number }>("select public.add_shelf_to_list($1) as n", [shelf])))[0].n).toBe(0);
    expect((await db.as(priya, (q) => q<{ n: number }>("select public.add_shelf_to_list($1) as n", [shelf])))[0].n).toBe(0);
    expect(await db.admin("select 1 from public.user_books where user_id = $1", [stranger])).toHaveLength(0);
  });
});

describe("saving a copy", () => {
  let copy: string;

  it("makes a shelf of your own with the same books in the same order, and says where it came from", async () => {
    copy = (await db.as(jo, (q) => q<{ id: string }>("select public.save_shelf_copy($1) as id", [shelf])))[0].id;
    const mine = (await page(jo, copy))!;
    expect(mine).toMatchObject({ viewer: "owner", name: "Cozy fantasy for beginners", description: "Low stakes, warm people and a pot of tea.", numbered: true, visibility: "library" });
    expect(mine.shared_at).toBeNull();
    expect(titles(mine)).toEqual(["Legends & Lattes", "The House in the Cerulean Sea", "Howl's Moving Castle", "The Goblin Emperor"]);
    // Her notes and "suggested by" are hers; the books went on Jo's Want to read.
    expect(mine.books.every((b) => b.note === null && b.suggested_by === null)).toBe(true);
    expect(mine.copied_from).toMatchObject({ owner: { id: priya }, shelf: { id: shelf, name: "Cozy fantasy for beginners" } });
    expect(await db.admin("select 1 from public.user_books where user_id = $1 and status = 'want_to_read'", [jo])).toHaveLength(4);

    const [told] = await notes(priya, "shelf_copied");
    expect(told.data).toMatchObject({ actor_name: "Jo", collection_id: shelf, shelf_name: "Cozy fantasy for beginners" });
    expect((await page(priya))!.copies).toEqual({ count: 1, latest_name: "Jo" });
  });

  it("names a second copy apart, and never changes with the original", async () => {
    const second = (await db.as(jo, (q) => q<{ id: string }>("select public.save_shelf_copy($1) as id", [shelf])))[0].id;
    expect((await page(jo, second))!.name).toBe("Cozy fantasy for beginners (copy)");
    await db.admin("delete from public.collections where id = $1", [second]);
    await db.as(priya, (q) => q("delete from public.collection_books where collection_id = $1 and user_book_id = $2", [shelf, copies["Howl's Moving Castle"]]));
    expect(titles(await page(jo, copy))).toContain("Howl's Moving Castle");
    await db.as(priya, (q) => q("insert into public.collection_books (collection_id, user_book_id, position) values ($1, $2, 4)", [shelf, copies["Howl's Moving Castle"]]));
  });

  it("is for a shelf you can open, not your own, and can't be claimed by hand", async () => {
    await expect(db.as(priya, (q) => q("select public.save_shelf_copy($1)", [shelf]))).rejects.toThrow(/shelf not found/);
    await expect(db.as(stranger, (q) => q("select public.save_shelf_copy($1)", [shelf]))).rejects.toThrow(/shelf not found/);
    const forged = await db.as(sam, async (q) => (await q<{ id: string }>("insert into public.collections (name, copied_from, copied_from_user) values ('Looks copied', $1, $2) returning id", [shelf, priya]))[0].id);
    expect((await page(sam, forged))!.copied_from).toBeNull();
    expect(await notes(priya, "shelf_copied")).toHaveLength(1);
  });

  it("keeps the owner's name, not the shelf's, once the original can't be opened", async () => {
    // Jo's friend Sam... is not Jo's friend here: make them friends so Sam can open Jo's copy.
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [jo, sam]);
    expect((await page(sam, copy))!.copied_from).toMatchObject({ owner: { id: priya }, shelf: { id: shelf } });
    await setShelf("visibility = 'private'");
    expect((await page(sam, copy))!.copied_from).toEqual({ owner: expect.objectContaining({ id: priya }), shelf: null });
    await setShelf("visibility = 'library'");
    // Somebody with only a link to the copy isn't told where it came from.
    await db.as(jo, (q) => q("update public.collections set visibility = 'link' where id = $1", [copy]));
    expect((await page(null, copy))!.copied_from).toBeNull();
  });
});

describe("reporting", () => {
  it("takes a shelf or a reply somebody else wrote, from people who can see it", async () => {
    const report = (user: string, type: string, id: string) =>
      db.as(user, async (q) => (await q<{ id: string }>("insert into public.reports (subject_type, subject_id, reason) values ($1, $2, 'harassment') returning id", [type, id]))[0].id);
    await expect(report(priya, "shelf", shelf)).rejects.toThrow(/unknown shelf/);
    await expect(report(stranger, "shelf", shelf)).rejects.toThrow(/unknown shelf/);
    const aboutShelf = await report(sam, "shelf", shelf);

    const mine = await reply(sam, "Something rude");
    await expect(report(sam, "shelf_reply", mine)).rejects.toThrow(/unknown reply/);
    await expect(report(stranger, "shelf_reply", mine)).rejects.toThrow(/unknown reply/);
    const aboutReply = await report(priya, "shelf_reply", mine);

    const inbox = await db.as(operator, (q) => q<{ id: string; subject_type: string; content: string; target_name: string; content_gone: boolean }>("select * from public.operator_reports()"));
    expect(inbox.find((r) => r.id === aboutShelf)).toMatchObject({ target_name: "Priya", content_gone: false });
    expect(inbox.find((r) => r.id === aboutShelf)!.content).toContain("Cozy fantasy for beginners · Low stakes, warm people and a pot of tea. · The one that started it.");
    expect(inbox.find((r) => r.id === aboutReply)).toMatchObject({ content: "Something rude", target_name: "Sam" });

    await db.as(operator, (q) => q("select public.operator_resolve_report($1, 'remove')", [aboutReply]));
    expect(await db.admin("select 1 from public.shelf_replies where id = $1", [mine])).toHaveLength(0);
    await db.as(operator, (q) => q("select public.operator_resolve_report($1, 'remove')", [aboutShelf]));
    expect(await page(sam)).toBeNull();
    expect((await page(priya))!.visibility).toBe("private");
  });
});
