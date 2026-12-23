import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// 20270305000100_private_books_streak_fixes.sql: a private copy is hidden from everyone else but
// still counts in its owner's numbers; a fixed day keeps a streak going and nothing more.

let db: TestDb;
let reader: string;
let friend: string;
let clubmate: string;
let club: string;
let secretBook: string;
let openBook: string;
let secretCopy: string;
let openCopy: string;
let secretEvent: number;

const ids = (rows: { id: string }[]) => rows.map((r) => r.id).sort();

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("private-reader@example.com");
  friend = await db.createUser("private-friend@example.com");
  clubmate = await db.createUser("private-clubmate@example.com");
  const book = async (title: string) =>
    (await db.admin<{ id: string }>("insert into public.books (title, authors, page_count) values ($1, '{An Author}', 300) returning id", [title]))[0].id;
  secretBook = await book("A Secret Book");
  openBook = await book("An Open Book");
  const own = (user: string, bookId: string, status = "reading") =>
    db.as(user, async (q) => (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, $2) returning id", [bookId, status]))[0].id);
  secretCopy = await own(reader, secretBook);
  openCopy = await own(reader, openBook);
  await own(friend, secretBook);

  await db.as(reader, (q) => q("insert into public.friendships (addressee_id) values ($1)", [friend]));
  await db.as(friend, (q) => q("update public.friendships set status = 'accepted' where addressee_id = $1", [friend]));
  club = await db.as(reader, async (q) => (await q<{ id: string }>("select public.create_club('Quiet Readers') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [club, clubmate]);

  const log = (copy: string, percent: number) =>
    db.as(reader, async (q) =>
      (await q<{ id: number }>("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', $2) returning id", [copy, percent]))[0].id,
    );
  secretEvent = await log(secretCopy, 20);
  await log(openCopy, 10);
  await db.as(reader, (q) =>
    q("insert into public.quotes (book_id, body, percent) values ($1, 'A secret line', 5), ($2, 'An open line', 5)", [secretBook, openBook]),
  );
  await db.as(reader, (q) => q("update public.user_books set rating = 9, review = 'Loved it' where id = $1", [secretCopy]));
});

afterAll(async () => {
  await db?.close();
});

describe("private books", () => {
  it("start out shared, and only the owner can make one private", async () => {
    const before = await db.as(friend, (q) => q<{ id: string }>("select id from public.user_books where user_id = $1", [reader]));
    expect(ids(before)).toEqual([openCopy, secretCopy].sort());
    await db.as(friend, (q) => q("update public.user_books set private = true where id = $1", [openCopy]));
    await db.as(reader, (q) => q("update public.user_books set private = true where id = $1", [secretCopy]));
    const flags = await db.admin<{ id: string; private: boolean }>("select id, private from public.user_books where user_id = $1", [reader]);
    expect(Object.fromEntries(flags.map((r) => [r.id, r.private]))).toEqual({ [secretCopy]: true, [openCopy]: false });
  });

  it("hide the copy and its log from friends and clubmates, not from the owner", async () => {
    for (const viewer of [friend, clubmate]) {
      const copies = await db.as(viewer, (q) => q<{ id: string }>("select id from public.user_books where user_id = $1", [reader]));
      expect(ids(copies)).toEqual([openCopy]);
      const events = await db.as(viewer, (q) => q<{ user_book_id: string }>("select user_book_id from public.progress_events where user_id = $1", [reader]));
      expect(events.map((e) => e.user_book_id)).toEqual([openCopy]);
    }
    const mine = await db.as(reader, (q) => q<{ id: string }>("select id from public.user_books where user_id = $1", [reader]));
    expect(ids(mine)).toEqual([openCopy, secretCopy].sort());
    const myEvents = await db.as(reader, (q) => q("select id from public.progress_events where user_id = $1", [reader]));
    expect(myEvents).toHaveLength(2);
  });

  it("keep its quotes off feeds and profiles", async () => {
    const seen = await db.as(friend, (q) => q<{ body: string }>("select body from public.quotes where user_id = $1", [reader]));
    expect(seen.map((r) => r.body)).toEqual(["An open line"]);
    const profile = await db.as(friend, (q) => q<{ r: { quotes: { body: string }[] } }>("select public.reader_quotes($1) as r", [reader]));
    expect(profile[0].r.quotes.map((x) => x.body)).toEqual(["An open line"]);
    const own = await db.as(reader, (q) => q<{ r: { quotes: { body: string }[] } }>("select public.reader_quotes($1) as r", [reader]));
    expect(own[0].r.quotes.map((x) => x.body).sort()).toEqual(["A secret line", "An open line"]);
  });

  it("leave the reader off the book's page and its ratings", async () => {
    const people = await db.as(friend, (q) => q<{ user_id: string }>("select user_id from public.book_people($1)", [secretBook]));
    expect(people).toEqual([]);
    const open = await db.as(friend, (q) => q<{ user_id: string }>("select user_id from public.book_people($1)", [openBook]));
    expect(open.map((p) => p.user_id)).toEqual([reader]);
  });

  it("can't be cheered, and never show as Reading now", async () => {
    await expect(
      db.as(friend, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'party')", [secretEvent])),
    ).rejects.toThrow();
    await db.as(reader, (q) => q("select public.set_reading_now($1)", [secretBook]));
    expect(await db.admin("select * from public.reading_presence where user_id = $1", [reader])).toEqual([]);
    await db.as(reader, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 25)", [secretCopy]));
    expect(await db.admin("select * from public.reading_presence where user_id = $1", [reader])).toEqual([]);
  });

  it("take Reading now down when a book is made private", async () => {
    await db.as(reader, (q) => q("update public.user_books set private = false where id = $1", [secretCopy]));
    await db.as(reader, (q) => q("select public.set_reading_now($1)", [secretBook]));
    expect(await db.as(friend, (q) => q("select book_id from public.reading_presence"))).toEqual([{ book_id: secretBook }]);
    await db.as(reader, (q) => q("update public.user_books set private = true where id = $1", [secretCopy]));
    expect(await db.admin("select * from public.reading_presence where user_id = $1", [reader])).toEqual([]);
  });

  it("stay off Top 8 and featured picks for others", async () => {
    await db.as(reader, (q) => q("insert into public.top_books (book_id, position) values ($1, 1), ($2, 2)", [secretBook, openBook]));
    type Space = { top_books: { id: string }[] };
    const theirs = await db.as(friend, (q) => q<{ s: Space }>("select public.profile_space($1) as s", [reader]));
    expect(theirs[0].s.top_books.map((b) => b.id)).toEqual([openBook]);
    const mine = await db.as(reader, (q) => q<{ s: Space }>("select public.profile_space($1) as s", [reader]));
    expect(mine[0].s.top_books.map((b) => b.id)).toEqual([secretBook, openBook]);
  });

  it("still count in the numbers others see, which never name the book", async () => {
    await db.as(reader, (q) => q("update public.user_books set status = 'finished' where id = $1", [secretCopy]));
    const summary = await db.as(friend, (q) => q<{ books_all_time: number }>("select books_all_time from public.reader_summary($1)", [reader]));
    expect(summary[0].books_all_time).toBe(1);
    const board = await db.as(clubmate, (q) =>
      q<{ user_id: string; books_this_year: number }>("select user_id, books_this_year from public.club_leaderboard($1)", [club]),
    );
    expect(board.find((r) => r.user_id === reader)?.books_this_year).toBe(1);
  });
});

describe("streak fixes", () => {
  const day = (back: number) => `(now() at time zone 'UTC')::date - ${back}`;
  const fix = (user: string, back: number) => db.as(user, (q) => q(`select public.fix_streak_day(${day(back)}, 'UTC')`));
  const fixed = (user: string) => db.as(user, (q) => q<{ day: string }>("select day::text from public.streak_fixes order by day"));

  it("mark a day from the past week, never today or the future or further back", async () => {
    await fix(reader, 1);
    await expect(fix(reader, 0)).rejects.toThrow(/not_past/);
    await expect(fix(reader, -1)).rejects.toThrow(/not_past/);
    await expect(fix(reader, 8)).rejects.toThrow(/too_old/);
    expect(await fixed(reader)).toHaveLength(1);
    await expect(db.as(null, (q) => q(`select public.fix_streak_day(${day(2)}, 'UTC')`))).rejects.toThrow();
  });

  it("keep the streak going where others see it, and are the owner's to see", async () => {
    // The reader logged today; yesterday is fixed, so the streak is two days.
    await db.admin("delete from public.progress_events where user_id = $1 and created_at < now() - interval '1 hour'", [reader]);
    const summary = await db.as(friend, (q) => q<{ streak: number; days_this_week: number }>("select streak, days_this_week from public.reader_summary($1)", [reader]));
    expect(summary[0]).toEqual({ streak: 2, days_this_week: 1 });
    const board = await db.as(clubmate, (q) => q<{ user_id: string; streak: number }>("select user_id, streak from public.club_leaderboard($1)", [club]));
    expect(board.find((r) => r.user_id === reader)?.streak).toBe(2);
    expect(await fixed(friend)).toEqual([]);
    await expect(db.as(friend, (q) => q("insert into public.streak_fixes (user_id, day) values ($1, current_date - 3)", [friend]))).rejects.toThrow();
  });

  it("stop at four in any 30 days, and can be taken back", async () => {
    await fix(reader, 2);
    await fix(reader, 3);
    await fix(reader, 4);
    await expect(fix(reader, 5)).rejects.toThrow(/no_fixes_left/);
    // Fixing a day already fixed is fine.
    await fix(reader, 4);
    await db.as(reader, (q) => q(`select public.unfix_streak_day(${day(4)})`));
    await fix(reader, 5);
    expect(await fixed(reader)).toHaveLength(4);
  });
});

// 20270306000100_private_books_followups.sql: the places the first pass missed.
describe("private books, second pass", () => {
  let hiddenBook: string;
  let hiddenCopy: string;
  type Sent = { kind: string; percent: number | null; outcome: string | null; reached_at: string | null; book: { id: string } };
  const sentAbout = async (bookId: string) =>
    (await db.as(friend, (q) => q<{ r: Sent[] }>("select public.sent_friend_notes() as r")))[0].r.filter((n) => n.book.id === bookId);
  const told = (kind: string) =>
    db.admin<{ subject_id: string }>("select subject_id from public.notifications where user_id = $1 and kind = $2", [reader, kind]);

  beforeAll(async () => {
    hiddenBook = (
      await db.admin<{ id: string }>(
        "insert into public.books (title, authors, page_count, subjects) values ('A Hidden Case', '{An Author}', 300, '{true-crime}') returning id",
      )
    )[0].id;
    hiddenCopy = await db.as(reader, async (q) => (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [hiddenBook]))[0].id);
    await db.as(reader, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 20)", [hiddenCopy]));
    await db.as(reader, (q) => q("update public.user_books set private = true where id = $1", [hiddenCopy]));
  });

  it("keep shared quotes off the book's page for everyone else", async () => {
    type Page = { locked_count: number; quotes: { body: string }[] };
    // The friend has finished the same book, so nothing is held back for spoilers.
    await db.as(friend, (q) => q("update public.user_books set status = 'finished' where book_id = $1", [secretBook]));
    const theirs = await db.as(friend, (q) => q<{ r: Page }>("select public.book_quotes($1) as r", [secretBook]));
    expect(theirs[0].r.quotes).toEqual([]);
    expect(theirs[0].r.locked_count).toBe(0);
    const open = await db.as(friend, (q) => q<{ r: Page }>("select public.book_quotes($1) as r", [openBook]));
    expect(open[0].r.quotes.map((x) => x.body)).toEqual(["An open line"]);
    const mine = await db.as(reader, (q) => q<{ r: Page }>("select public.book_quotes($1) as r", [secretBook]));
    expect(mine[0].r.quotes.map((x) => x.body)).toEqual(["A secret line"]);
  });

  it("don't tell a friend who recommends the book that it's already there", async () => {
    await db.as(friend, (q) => q("insert into public.friend_notes (recipient_id, book_id, kind, body) values ($1, $2, 'recommend', 'Try this')", [reader, hiddenBook]));
    await db.as(friend, (q) => q("insert into public.friend_notes (recipient_id, book_id, kind, body) values ($1, $2, 'recommend', 'And this')", [reader, openBook]));
    expect((await sentAbout(hiddenBook)).map((n) => n.outcome)).toEqual([null]);
    // A copy the friend can see still answers, as before.
    expect((await sentAbout(openBook)).map((n) => n.outcome)).toEqual(["added"]);
    const raw = await db.as(friend, (q) => q<{ outcome: string | null }>("select outcome from public.friend_notes where book_id = $1", [hiddenBook]));
    expect(raw).toEqual([{ outcome: null }]);
  });

  it("don't let notes left at spots follow the reader through the book", async () => {
    await db.as(friend, (q) =>
      q("insert into public.friend_notes (recipient_id, book_id, kind, percent, body) values ($1, $2, 'spot', 10, 'Early'), ($1, $2, 'spot', 30, 'Later')", [reader, hiddenBook]),
    );
    const spots = async () => (await sentAbout(hiddenBook)).filter((n) => n.kind === "spot").map((n) => n.reached_at);
    expect(await spots()).toEqual([null, null]);
    // The reader is at 20%: the first note is theirs to read already, and they were told so.
    const readable = () => db.as(reader, (q) => q<{ body: string }>("select body from public.friend_notes where book_id = $1 and kind = 'spot' order by percent", [hiddenBook]));
    expect((await readable()).map((n) => n.body)).toEqual(["Early"]);
    expect(await told("spot_note_reached")).toHaveLength(1);
    expect(await told("spot_note")).toHaveLength(1);

    await db.as(reader, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 40)", [hiddenCopy]));
    expect((await readable()).map((n) => n.body)).toEqual(["Early", "Later"]);
    expect(await spots()).toEqual([null, null]);
    const raw = await db.as(friend, (q) => q<{ reached_at: string | null }>("select reached_at from public.friend_notes where book_id = $1 and kind = 'spot'", [hiddenBook]));
    expect(raw.map((n) => n.reached_at)).toEqual([null, null]);
    expect(await told("spot_note_reached")).toHaveLength(2);
    expect(await told("spot_note")).toHaveLength(0);

    // Told once per note, however often the place moves; and nobody else can read the marks.
    await db.as(reader, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 50)", [hiddenCopy]));
    expect(await told("spot_note_reached")).toHaveLength(2);
    await expect(db.as(friend, (q) => q("select * from app.friend_note_reached"))).rejects.toThrow();
    await expect(db.as(reader, (q) => q("select * from app.friend_note_reached"))).rejects.toThrow();
  });

  it("stamp the notes again once the reader shares the book, without telling them twice", async () => {
    await db.as(reader, (q) => q("update public.user_books set private = false where id = $1", [hiddenCopy]));
    await db.as(reader, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 55)", [hiddenCopy]));
    const sent = (await sentAbout(hiddenBook)).filter((n) => n.kind === "spot");
    expect(sent.every((n) => n.reached_at !== null)).toBe(true);
    expect(await told("spot_note_reached")).toHaveLength(2);
    await db.as(reader, (q) => q("update public.user_books set private = true where id = $1", [hiddenCopy]));
  });

  it("keep the club board to the club's members", async () => {
    const outsider = await db.createUser("private-outsider@example.com");
    await db.as(outsider, (q) => q("insert into public.friendships (addressee_id) values ($1)", [reader]));
    await db.as(reader, (q) => q("update public.friendships set status = 'accepted' where addressee_id = $1", [reader]));
    // A friend of the reader's who isn't in the club learns nothing from its id.
    expect(await db.as(outsider, (q) => q("select user_id from public.club_leaderboard($1)", [club]))).toEqual([]);
    const board = await db.as(clubmate, (q) => q<{ user_id: string }>("select user_id from public.club_leaderboard($1)", [club]));
    expect(board.map((r) => r.user_id)).toContain(reader);
  });

  it("leave a private book's genre and series out of the portrait others see", async () => {
    type Portrait = { books: number; genre_books: number; genres: { slug: string; books: number }[]; series: { started: number } };
    await db.admin("update public.books set subjects = '{fantasy}', series_name = 'Open Tales', series_position = 1 where id = $1", [openBook]);
    await db.admin("update public.books set series_name = 'Hidden Cases', series_position = 1 where id = $1", [hiddenBook]);
    await db.as(reader, (q) => q("update public.user_books set status = 'finished' where id = any($1)", [[openCopy, hiddenCopy]]));
    const theirs = (await db.as(friend, (q) => q<{ r: Portrait }>("select public.reader_portrait($1) as r", [reader])))[0].r;
    expect(theirs.genres).toEqual([{ slug: "fantasy", books: 1 }]);
    expect(theirs.genre_books).toBe(1);
    expect(theirs.series.started).toBe(1);
    // The totals still count every finished book, and the reader sees their own in full.
    expect(theirs.books).toBe(3);
    const mine = (await db.as(reader, (q) => q<{ r: Portrait }>("select public.reader_portrait($1) as r", [reader])))[0].r;
    expect(mine.genres.map((g) => g.slug).sort()).toEqual(["fantasy", "true-crime"]);
    expect(mine.series.started).toBe(2);
  });

  // 20270310000100_small_fixes.sql
  it("keep the reader's place out of a race to finish the book", async () => {
    const race = (
      await db.admin<{ id: string }>("insert into public.books (title, authors, page_count) values ('A Raced Book', '{An Author}', 300) returning id")
    )[0].id;
    const copies: Record<string, string> = {};
    for (const user of [reader, friend]) {
      copies[user] = await db.as(user, async (q) =>
        (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [race]))[0].id,
      );
    }
    const logAt = (user: string, percent: number) =>
      db.as(user, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', $2)", [copies[user], percent]));
    const share = (on: boolean) => db.as(reader, (q) => q("update public.user_books set private = $2 where id = $1", [copies[reader], !on]));
    const duel = await db.as(friend, async (q) =>
      (await q<{ id: string }>("select public.create_duel($1, 'finish', null, $2) as id", [reader, race]))[0].id,
    );
    await db.as(reader, (q) => q("select public.respond_duel($1, true)", [duel]));
    await logAt(reader, 60);
    await logAt(friend, 25);
    type Scores = { status: string; challenger_score: string | null; opponent_score: string | null };
    const num = (v: string | number | null) => (v === null ? null : Number(v));
    const seenBy = async (user: string) => {
      const [now] = await db.as(user, (q) => q<Scores>("select status, challenger_score, opponent_score from public.my_duels() where id = $1", [duel]));
      const [{ r }] = await db.as(user, (q) => q<{ r: (Scores & { book: { title: string } })[] }>("select public.my_duel_history() as r"));
      const old = r.find((d) => d.book?.title === "A Raced Book")!;
      const scores = [num(now.challenger_score), num(now.opponent_score)];
      expect([num(old.challenger_score), num(old.opponent_score)]).toEqual(scores);
      return scores;
    };
    expect(await seenBy(friend)).toEqual([25, 60]);
    await share(false);
    expect(await seenBy(friend)).toEqual([25, null]);
    expect(await seenBy(reader)).toEqual([25, 60]);

    // The friend wins: how far the reader got stays hidden, and there's no other way to read it.
    await logAt(friend, 100);
    expect(await seenBy(friend)).toEqual([100, null]);
    expect(await seenBy(reader)).toEqual([100, 60]);
    await expect(db.as(friend, (q) => q("select opponent_score from public.duels"))).rejects.toThrow(/permission denied/);
    // Shared again, it shows again.
    await share(true);
    expect(await seenBy(friend)).toEqual([100, 60]);
  });
});
