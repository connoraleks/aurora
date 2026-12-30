import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/**
 * Reviews friends can answer: a finished, rated or reviewed copy takes cheers and a thread of
 * replies, shows in friends' Activity once, and stays covered for somebody still reading.
 */

let db: TestDb;
let maya: string; // the reviewer
let sam: string; // Maya's friend
let jo: string; // Maya's friend too
let priya: string; // Maya's clubmate, not her friend
let stranger: string; // nobody to Maya
let pat: string; // shares their shelf with everyone, and is nobody's friend
let book: string;
let other: string;
let copy: string; // Maya's copy of `book`
let finish: string; // her 100% log of it

interface Card {
  id: string;
  user: { id: string; display_name: string };
  book: { id: string; title: string };
  status: string;
  rating: number | null;
  review: string | null;
  moods: string[];
  waits: boolean;
  my_percent: number | null;
  cheers: { emoji: string; from_user: string }[];
  reply_count: number;
  last_reply: { author_id: string; author_name: string; body: string } | null;
}

const upsertBook = (user: string, title: string) => db.as(user, async (q) => (await q<{ id: string }>("select public.upsert_book($1) as id", [title]))[0].id);
const shelve = (user: string, bookId: string, status: string, percent = 0) =>
  db.as(user, async (q) => (await q<{ id: string }>("insert into public.user_books (book_id, status, progress_percent) values ($1, $2, $3) returning id", [bookId, status, percent]))[0].id);
const feed = (viewer: string, users: string[]) => db.as(viewer, async (q) => (await q<{ card: Card }>("select f as card from public.review_feed($1) f", [users])).map((r) => r.card));
const thread = (viewer: string, id: string) =>
  db.as(viewer, async (q) => (await q<{ t: { review: Card; replies: { id: string; author: { id: string }; body: string }[] } | null }>("select public.review_thread($1) as t", [id]))[0].t);
const reply = (author: string, id: string, body: string) =>
  db.as(author, async (q) => (await q<{ id: string }>("insert into public.review_replies (user_book_id, body) values ($1, $2) returning id", [id, body]))[0].id);
const notes = (user: string, kind: string) =>
  db.as(user, (q) => q<{ data: Record<string, unknown>; subject_id: string; read_at: string | null }>("select data, subject_id, read_at from public.notifications where kind = $1 order by updated_at", [kind]));
const sharedAt = async (id: string) => (await db.admin<{ at: string | null }>("select review_shared_at::text as at from public.user_books where id = $1", [id]))[0].at;

beforeAll(async () => {
  db = await createTestDb();
  maya = await db.createUser("rv-maya@example.com", { display_name: "Maya" });
  sam = await db.createUser("rv-sam@example.com", { display_name: "Sam" });
  jo = await db.createUser("rv-jo@example.com", { display_name: "Jo" });
  priya = await db.createUser("rv-priya@example.com", { display_name: "Priya" });
  stranger = await db.createUser("rv-stranger@example.com", { display_name: "Stranger" });
  pat = await db.createUser("rv-pat@example.com", { display_name: "Pat" });
  for (const [id, name] of [[maya, "Maya"], [sam, "Sam"], [jo, "Jo"], [priya, "Priya"], [pat, "Pat"]]) {
    await db.admin("update public.profiles set display_name = $2 where id = $1", [id, name]);
  }
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted'), ($2, $3, 'accepted')", [maya, sam, jo]);
  const club = await db.as(maya, async (q) => (await q<{ id: string }>("select public.create_club('Review Club') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [club, priya]);
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone')", [pat]);
  book = await upsertBook(maya, "Piranesi");
  other = await upsertBook(maya, "Babel");
  copy = await shelve(maya, book, "reading", 40);
  finish = await db.as(maya, async (q) => (await q<{ id: string }>("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 100) returning id", [copy]))[0].id);
  await db.as(maya, (q) => q("update public.user_books set status = 'finished' where id = $1", [copy]));
});

afterAll(async () => {
  await db?.close();
});

describe("when a review goes to friends", () => {
  it("is stamped for the stars, once more for the first words, and not for edits", async () => {
    expect(await sharedAt(copy)).toBeNull();
    await db.as(maya, (q) => q("update public.user_books set rating = 9 where id = $1", [copy]));
    const stars = await sharedAt(copy);
    expect(stars).not.toBeNull();
    await db.as(maya, (q) => q("update public.user_books set rating = 8, moods = '{mysterious}' where id = $1", [copy]));
    expect(await sharedAt(copy)).toBe(stars);
    await db.as(maya, (q) => q("update public.user_books set review = 'The House gets kinder with every chapter.' where id = $1", [copy]));
    const words = await sharedAt(copy);
    expect(words! > stars!).toBe(true);
    await db.as(maya, (q) => q("update public.user_books set review = 'The House gets kinder with every chapter, I think.' where id = $1", [copy]));
    expect(await sharedAt(copy)).toBe(words);
  });

  it("goes when the review is removed, and a copy that arrives rated is not news", async () => {
    const id = await shelve(jo, other, "finished", 100);
    await db.as(jo, (q) => q("update public.user_books set rating = 6 where id = $1", [id]));
    expect(await sharedAt(id)).not.toBeNull();
    await db.as(jo, (q) => q("update public.user_books set rating = null where id = $1", [id]));
    expect(await sharedAt(id)).toBeNull();
    await db.admin("delete from public.user_books where id = $1", [id]);

    const [imported] = await db.as(jo, (q) => q<{ id: string }>("insert into public.user_books (book_id, status, rating, progress_percent) values ($1, 'finished', 8, 100) returning id", [other]));
    expect(await sharedAt(imported.id)).toBeNull();
    await db.admin("delete from public.user_books where id = $1", [imported.id]);
  });

  it("keeps an older review where it was when it is edited", async () => {
    const id = await shelve(priya, other, "finished", 100);
    // As a review written before this column existed.
    await db.admin("alter table public.user_books disable trigger user");
    await db.admin("update public.user_books set rating = 7, review = 'Old words', reviewed_at = now() - interval '40 days' where id = $1", [id]);
    await db.admin("alter table public.user_books enable trigger user");
    expect(await sharedAt(id)).toBeNull();
    // Friends still see it at its old time...
    const [before] = await db.admin<{ old: boolean }>("select app.review_shared_time(ub) < now() - interval '39 days' as old from public.user_books ub where id = $1", [id]);
    expect(before.old).toBe(true);
    // ...and an edit doesn't bring it back to the top.
    await db.as(priya, (q) => q("update public.user_books set review = 'Old words, fixed' where id = $1", [id]));
    const [after] = await db.admin<{ old: boolean }>("select review_shared_at < now() - interval '39 days' as old from public.user_books where id = $1", [id]);
    expect(after.old).toBe(true);
    await db.admin("delete from public.user_books where id = $1", [id]);
  });
});

describe("cheers on a review", () => {
  it("come from people who may see the reader, and fold the finish's cheers in", async () => {
    // Sam cheered the finish itself before there were stars; Jo cheers the review.
    await db.as(sam, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'clap')", [finish]));
    const [given] = await db.as(jo, (q) => q<{ to_user: string }>("insert into public.cheers (user_book_id, emoji) values ($1, 'fire') returning to_user", [copy]));
    expect(given.to_user).toBe(maya);
    const [card] = await feed(priya, [maya]);
    expect(card.cheers).toEqual(expect.arrayContaining([{ emoji: "clap", from_user: sam }, { emoji: "fire", from_user: jo }]));
    expect(card.cheers).toHaveLength(2);
    const last = (await notes(maya, "cheer")).at(-1)!;
    expect(last.data).toMatchObject({ user_book_id: copy, part: "review", book_title: "Piranesi", emoji: "fire" });
  });

  it("refuses your own review, a stranger, a private copy and a book that is only on the list", async () => {
    await expect(db.as(maya, (q) => q("insert into public.cheers (user_book_id, emoji) values ($1, 'clap')", [copy]))).rejects.toThrow(/your own/);
    await expect(db.as(stranger, (q) => q("insert into public.cheers (user_book_id, emoji) values ($1, 'clap')", [copy]))).rejects.toThrow(/not found/);
    const wanted = await shelve(maya, other, "want_to_read");
    await expect(db.as(sam, (q) => q("insert into public.cheers (user_book_id, emoji) values ($1, 'clap')", [wanted]))).rejects.toThrow(/not found/);
    await db.as(maya, (q) => q("update public.user_books set status = 'finished', private = true where id = $1", [wanted]));
    await expect(db.as(sam, (q) => q("insert into public.cheers (user_book_id, emoji) values ($1, 'clap')", [wanted]))).rejects.toThrow(/not found/);
    await db.admin("delete from public.user_books where id = $1", [wanted]);
    // One subject at a time.
    await expect(db.as(sam, (q) => q("insert into public.cheers (user_book_id, progress_event_id, emoji) values ($1, $2, 'party')", [copy, finish]))).rejects.toThrow(/cheers_one_subject/);
  });

  it("are taken back from the review and from the finish at once", async () => {
    await db.as(sam, (q) => q("insert into public.cheers (user_book_id, emoji) values ($1, 'clap')", [copy]));
    await db.as(sam, (q) => q("select public.uncheer_review($1, 'clap')", [copy]));
    const [card] = await feed(priya, [maya]);
    expect(card.cheers).toEqual([{ emoji: "fire", from_user: jo }]);
    // Only your own.
    await db.as(sam, (q) => q("select public.uncheer_review($1, 'fire')", [copy]));
    expect((await feed(priya, [maya]))[0].cheers).toHaveLength(1);
  });
});

describe("replies under a review", () => {
  let samReply: string;
  let joReply: string;

  it("are written by the reviewer's friends and clubmates, and by the reviewer", async () => {
    samReply = await reply(sam, copy, "  The statues chapter got me too.  ");
    joReply = await reply(priya, copy, "Adding it to my list.");
    await reply(maya, copy, "Glad you both liked it.");
    const t = await thread(sam, copy);
    expect(t!.replies.map((r) => r.body)).toEqual(["The statues chapter got me too.", "Adding it to my list.", "Glad you both liked it."]);
    expect(t!.replies.map((r) => r.author.id)).toEqual([sam, priya, maya]);
    expect(t!.review.reply_count).toBe(3);
    expect(t!.review.last_reply).toMatchObject({ author_id: maya, author_name: "Maya" });
    const [row] = await db.admin<{ reviewer_id: string }>("select reviewer_id from public.review_replies where id = $1", [samReply]);
    expect(row.reviewer_id).toBe(maya);
  });

  it("can't be written by a stranger, as someone else, empty or too long", async () => {
    await expect(reply(stranger, copy, "Hello")).rejects.toThrow(/not found/);
    // A reply is always its writer's, whatever the request says.
    const [spoofed] = await db.as(sam, (q) => q<{ id: string; author_id: string }>("insert into public.review_replies (user_book_id, author_id, body) values ($1, $2, 'As Jo') returning id, author_id", [copy, jo]));
    expect(spoofed.author_id).toBe(sam);
    await db.admin("delete from public.review_replies where id = $1", [spoofed.id]);
    await expect(reply(sam, copy, "   ")).rejects.toThrow(/review_replies_body_length/);
    await expect(reply(sam, copy, "x".repeat(1001))).rejects.toThrow(/review_replies_body_length/);
    expect(await thread(stranger, copy)).toBeNull();
    expect(await db.as(stranger, (q) => q("select id from public.review_replies"))).toEqual([]);
  });

  it("can be read under an open shelf by anyone, and written only by that reader's people", async () => {
    const open = await shelve(pat, book, "finished", 100);
    await db.as(pat, (q) => q("update public.user_books set rating = 10 where id = $1", [open]));
    expect((await thread(sam, open))!.review.rating).toBe(10);
    await expect(reply(sam, open, "Nice")).rejects.toThrow(/not found/);
    await db.admin("delete from public.user_books where id = $1", [open]);
  });

  it("can't be edited, and are removed by their writer or by the reviewer", async () => {
    await expect(db.as(sam, (q) => q("update public.review_replies set body = 'Changed' where id = $1", [samReply]))).rejects.toThrow(/permission denied/);
    // Jo is neither the writer nor the reviewer.
    await db.as(jo, (q) => q("delete from public.review_replies where id = $1", [samReply]));
    expect((await thread(sam, copy))!.replies).toHaveLength(3);
    await db.as(maya, (q) => q("delete from public.review_replies where id = $1", [joReply]));
    await db.as(sam, (q) => q("delete from public.review_replies where id = $1", [samReply]));
    expect((await thread(sam, copy))!.replies.map((r) => r.author.id)).toEqual([maya]);
  });

  it("are hidden across a block and with a private copy", async () => {
    const fromJo = await reply(jo, copy, "From Jo");
    await db.as(priya, (q) => q("insert into public.blocks (blocked_id) values ($1)", [jo]));
    expect((await thread(priya, copy))!.replies.map((r) => r.body)).not.toContain("From Jo");
    expect((await thread(sam, copy))!.replies.map((r) => r.body)).toContain("From Jo");
    await db.admin("delete from public.blocks where blocker_id = $1", [priya]);
    // A writer the reviewer blocked is gone from the thread for everyone.
    await db.as(maya, (q) => q("insert into public.blocks (blocked_id) values ($1)", [jo]));
    expect((await thread(sam, copy))!.replies.map((r) => r.body)).not.toContain("From Jo");
    await db.admin("delete from public.blocks where blocker_id = $1", [maya]);
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted') on conflict do nothing", [maya, jo]);

    await db.as(maya, (q) => q("update public.user_books set private = true where id = $1", [copy]));
    expect(await thread(sam, copy)).toBeNull();
    expect(await db.as(sam, (q) => q("select id from public.review_replies"))).toEqual([]);
    expect((await thread(maya, copy))!.replies.length).toBeGreaterThan(0);
    await expect(reply(sam, copy, "Still there?")).rejects.toThrow(/not found/);
    await db.as(maya, (q) => q("update public.user_books set private = false where id = $1", [copy]));
    await db.admin("delete from public.review_replies where id = $1", [fromJo]);
  });
});

describe("notifications", () => {
  it("tell the reviewer, then everyone who wrote in the thread, folded while unread", async () => {
    await db.admin("delete from public.review_replies");
    await db.admin("delete from public.notifications");
    const first = await reply(sam, copy, "Did you guess who the Other was?");
    let toMaya = await notes(maya, "review_reply");
    expect(toMaya).toHaveLength(1);
    expect(toMaya[0].subject_id).toBe(copy);
    expect(toMaya[0].data).toMatchObject({ actor_name: "Sam", book_title: "Piranesi", part: "review", reviewer_id: maya, reviewer_name: "Maya", snippet: "Did you guess who the Other was?", count: 1, yours: true });
    // Sam is not told about their own reply.
    expect(await notes(sam, "review_reply")).toHaveLength(0);

    await reply(jo, copy, "I did not.");
    toMaya = await notes(maya, "review_reply");
    expect(toMaya).toHaveLength(1);
    expect(toMaya[0].data).toMatchObject({ actor_name: "Jo", count: 2 });
    expect((await notes(sam, "review_reply"))[0].data).toMatchObject({ actor_name: "Jo", reviewer_name: "Maya", yours: false });

    // Maya answers: both writers hear, she doesn't.
    await reply(maya, copy, "Not until way too late.");
    expect((await notes(jo, "review_reply"))[0].data).toMatchObject({ actor_name: "Maya", reviewer_id: maya });
    expect((await notes(sam, "review_reply"))[0].data).toMatchObject({ actor_name: "Maya", count: 2 });
    expect(await notes(maya, "review_reply")).toHaveLength(1);
    await db.admin("delete from public.review_replies where id = $1", [first]);
  });

  it("go when the reply is taken back before it was read", async () => {
    await db.admin("delete from public.review_replies");
    await db.admin("delete from public.notifications");
    const id = await reply(sam, copy, "Never mind");
    expect(await notes(maya, "review_reply")).toHaveLength(1);
    await db.as(sam, (q) => q("delete from public.review_replies where id = $1", [id]));
    expect(await notes(maya, "review_reply")).toHaveLength(0);
  });

  it("tell friends of a new review only when they asked to hear", async () => {
    await db.admin("delete from public.notifications");
    await db.as(sam, (q) => q(`insert into public.user_settings (notify) values ('{"reviews": {"push": true, "email": false}}') on conflict (user_id) do update set notify = excluded.notify`));
    const id = await shelve(maya, other, "finished", 100);
    await db.as(maya, (q) => q("update public.user_books set rating = 7 where id = $1", [id]));
    // Stars alone are not a review.
    expect(await notes(sam, "friend_review")).toHaveLength(0);
    await db.as(maya, (q) => q("update public.user_books set review = 'Brilliant, then furious.' where id = $1", [id]));
    const toSam = await notes(sam, "friend_review");
    expect(toSam).toHaveLength(1);
    expect(toSam[0].data).toMatchObject({ actor_name: "Maya", book_title: "Babel", user_book_id: id });
    // Jo never switched it on, and Priya is a clubmate, not a friend.
    expect(await notes(jo, "friend_review")).toHaveLength(0);
    expect(await notes(priya, "friend_review")).toHaveLength(0);
    // An edit is not a new review.
    await db.as(maya, (q) => q("update public.user_books set review = 'Brilliant, then furious. Still thinking.' where id = $1", [id]));
    expect((await notes(sam, "friend_review"))[0].data.count).toBe(1);
    await db.admin("delete from public.user_books where id = $1", [id]);
  });
});

describe("Activity", () => {
  it("has one card for each friend and book, without your own and without private copies", async () => {
    const cards = await feed(sam, [maya, sam, jo]);
    expect(cards.map((c) => [c.user.id, c.book.title])).toEqual([[maya, "Piranesi"]]);
    expect(cards[0]).toMatchObject({ status: "finished", rating: 8, review: "The House gets kinder with every chapter, I think.", moods: ["mysterious"], waits: false, my_percent: null });
    await db.as(maya, (q) => q("update public.user_books set private = true where id = $1", [copy]));
    expect(await feed(sam, [maya])).toEqual([]);
    await db.as(maya, (q) => q("update public.user_books set private = false where id = $1", [copy]));
    // Nothing for somebody who may not see her shelf.
    expect(await feed(stranger, [maya])).toEqual([]);
  });

  it("has a finish with no stars yet, so it can be answered", async () => {
    const id = await shelve(jo, other, "reading", 90);
    await db.as(jo, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 100)", [id]));
    await db.as(jo, (q) => q("update public.user_books set status = 'finished' where id = $1", [id]));
    const cards = await feed(sam, [jo]);
    expect(cards).toHaveLength(1);
    expect(cards[0]).toMatchObject({ id, rating: null, review: null, status: "finished" });
    await reply(sam, id, "How was it?");
    expect((await feed(maya, [jo]))[0].last_reply).toMatchObject({ author_name: "Sam", body: "How was it?" });
    await db.admin("delete from public.user_books where id = $1", [id]);
  });

  it("says how far you are when you're still reading the book, unless your shield is off", async () => {
    const mine = await shelve(sam, book, "reading", 41);
    expect((await feed(sam, [maya]))[0].my_percent).toBe(41);
    await db.as(sam, (q) => q("update public.user_books set spoiler_shield = false where id = $1", [mine]));
    expect((await feed(sam, [maya]))[0].my_percent).toBeNull();
    await db.as(sam, (q) => q("update public.user_books set spoiler_shield = true, status = 'finished' where id = $1", [mine]));
    expect((await feed(sam, [maya]))[0].my_percent).toBeNull();
    await db.admin("delete from public.user_books where id = $1", [mine]);
  });

  it("keeps a buddy's review back until you finish too", async () => {
    const mine = await shelve(sam, book, "reading", 20);
    const read = await db.as(maya, async (q) => (await q<{ id: string }>("select public.start_buddy_read($1, $2) as id", [book, [sam]]))[0].id);
    await db.as(sam, (q) => q("select public.answer_buddy_read($1, true)", [read]));
    const [card] = await feed(sam, [maya]);
    expect(card).toMatchObject({ waits: true, rating: null, review: null, moods: [], last_reply: null });
    await db.as(sam, (q) => q("update public.user_books set status = 'finished' where id = $1", [mine]));
    expect((await feed(sam, [maya]))[0]).toMatchObject({ waits: false, rating: 8 });
    await db.admin("delete from public.buddy_reads where id = $1", [read]);
    await db.admin("delete from public.user_books where id = $1", [mine]);
  });

  it("shows no more than three from one reader on one day", async () => {
    const titles = ["One", "Two", "Three", "Four", "Five"];
    for (const title of titles) {
      const id = await shelve(jo, await upsertBook(jo, `Shelf of old reads ${title}`), "finished", 100);
      await db.as(jo, (q) => q("update public.user_books set rating = 8 where id = $1", [id]));
    }
    expect(await feed(sam, [jo])).toHaveLength(3);
    await db.admin("delete from public.user_books where user_id = $1", [jo]);
  });
});

describe("a book's page", () => {
  it("has a card for everyone who rated it, yours too", async () => {
    const mine = await shelve(sam, book, "finished", 100);
    await db.as(sam, (q) => q("update public.user_books set rating = 6 where id = $1", [mine]));
    const cards = await db.as(sam, async (q) => (await q<{ card: Card }>("select f as card from public.book_reviews($1) f", [book])).map((r) => r.card));
    expect(cards.map((c) => c.user.id).sort()).toEqual([maya, sam].sort());
    expect(await db.as(stranger, (q) => q("select f from public.book_reviews($1) f", [book]))).toEqual([]);
    await db.admin("delete from public.user_books where id = $1", [mine]);
  });

  const cardsOf = async (viewer: string, id: string) =>
    db.as(viewer, async (q) => (await q<{ card: Card }>("select f as card from public.book_reviews($1) f", [id])).map((r) => r.card));

  it("has a friend's card from another edition, and one card for a reader with two", async () => {
    // The same work as `book` (title and author), kept as an entry of its own.
    const [{ id: edition }] = await db.admin<{ id: string }>("insert into public.books (title, authors) select title, authors from public.books where id = $1 returning id", [book]);
    expect((await cardsOf(sam, edition)).map((c) => c.id)).toEqual([copy]);
    expect(await cardsOf(stranger, edition)).toEqual([]);

    // Jo gave the other edition stars and only finished this one: the card has the stars.
    const plain = await shelve(jo, book, "finished", 100);
    const starred = await shelve(jo, edition, "finished", 100);
    await db.as(jo, (q) => q("update public.user_books set rating = 7 where id = $1", [starred]));
    for (const id of [book, edition]) {
      expect((await cardsOf(sam, id)).filter((c) => c.user.id === jo)).toMatchObject([{ id: starred, rating: 7 }]);
    }
    // Kept private, it is nobody else's to see, whichever edition is open.
    await db.as(jo, (q) => q("update public.user_books set private = true where id = $1", [starred]));
    expect((await cardsOf(sam, edition)).filter((c) => c.user.id === jo)).toMatchObject([{ id: plain, rating: null }]);
    // An unrelated book brings nobody.
    expect((await cardsOf(sam, other)).map((c) => c.id)).not.toContain(copy);
    await db.admin("delete from public.user_books where id = any($1)", [[plain, starred]]);
    await db.admin("delete from public.books where id = $1", [edition]);
  });
});

describe("reports", () => {
  it("take a reply you can see and didn't write, and an operator can remove it", async () => {
    await db.admin("delete from public.review_replies");
    const id = await reply(jo, copy, "Something rude");
    await expect(db.as(jo, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('review_reply', $1, 'harassment')", [id]))).rejects.toThrow(/unknown reply/);
    await expect(db.as(stranger, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('review_reply', $1, 'harassment')", [id]))).rejects.toThrow(/unknown reply/);
    const [report] = await db.as(sam, (q) => q<{ id: string }>("insert into public.reports (subject_type, subject_id, reason) values ('review_reply', $1, 'harassment') returning id", [id]));

    await db.admin("insert into app.operators (user_id) values ($1)", [maya]);
    const rows = await db.as(maya, (q) => q<{ id: string; content: string; content_gone: boolean; target_user_id: string }>("select id, content, content_gone, target_user_id from public.operator_reports()"));
    expect(rows.find((r) => r.id === report.id)).toMatchObject({ content: "Something rude", content_gone: false, target_user_id: jo });
    await db.as(maya, (q) => q("select public.operator_resolve_report($1, 'remove')", [report.id]));
    expect((await thread(sam, copy))!.replies).toEqual([]);
    await db.admin("delete from app.operators where user_id = $1", [maya]);
  });
});
