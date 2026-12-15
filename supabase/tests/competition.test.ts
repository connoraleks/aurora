import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let ana: string;
let ben: string;
let cy: string;
let dee: string;
let stranger: string;
const books: Record<string, string> = {};
const shelf: Record<string, Record<string, string>> = {};

interface LeagueRow {
  user_id: string;
  pages: number;
  finishes: number;
  days: number;
  points: number;
  rank: number;
  days_rank: number;
}
interface DuelRow {
  id: string;
  status: string;
  metric: string;
  challenger_score: string | null;
  opponent_score: string | null;
  winner_id: string | null;
}
interface QuestRow {
  id: string;
  kind: string;
  target: number;
  progress: number;
  participants: number;
  completed_at: string | null;
  my_pages: number | null;
  helped: boolean;
}

/** Log progress as `user`, optionally some time ago (recorded then, too). */
async function log(user: string, book: string, percent: number, ago = "0 seconds", opts: { late?: boolean; source?: string } = {}) {
  const [{ id }] = await db.as(user, (q) =>
    q<{ id: string }>(
      "insert into public.progress_events (user_book_id, format, percent, created_at) values ($1, 'ebook', $2, now() - $3::interval) returning id",
      [shelf[user][book], percent, ago],
    ),
  );
  if (!opts.late) await db.admin("update public.progress_events set recorded_at = created_at where id = $1", [id]);
  if (opts.source) await db.admin("update public.progress_events set source = $2::public.reading_source where id = $1", [id, opts.source]);
  return id;
}

const league = (user: string, weeksAgo = 0) =>
  db.as(user, (q) => q<LeagueRow>("select * from public.friend_league('UTC', $1)", [weeksAgo]));
const duels = (user: string) => db.as(user, (q) => q<DuelRow>("select * from public.my_duels()"));
const quests = (user: string, club: string) => db.as(user, (q) => q<QuestRow>("select * from public.club_quests($1)", [club]));
const sync = (user: string) => db.as(user, (q) => q<{ key: string; level: number }>("select * from public.sync_achievements('UTC')"));
const board = async (user: string) =>
  Object.fromEntries(
    (await db.as(user, (q) => q<{ key: string; value: string; levels: number[] }>("select * from public.achievement_board($1, 'UTC')", [user]))).map(
      (r) => [r.key, r],
    ),
  );
const join = (user: string, joined = true) => db.as(user, (q) => q("select public.set_league_joined($1)", [joined]));
const pagesIn = (users: string[], from: string, to = "0 seconds") =>
  db.admin<{ user_id: string; pages: string; finishes: number; day: string }>(
    "select * from app.competition_pages($1::uuid[], now() - $2::interval, now() - $3::interval + interval '1 second', 'UTC')",
    [users, from, to],
  );

beforeAll(async () => {
  db = await createTestDb();
  ana = await db.createUser("comp-ana@example.com");
  ben = await db.createUser("comp-ben@example.com");
  cy = await db.createUser("comp-cy@example.com");
  dee = await db.createUser("comp-dee@example.com");
  stranger = await db.createUser("comp-stranger@example.com");
  // Ana is friends with Ben, Cy and Dee. The stranger knows nobody.
  await db.admin(
    "insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted'), ($1, $4, 'accepted')",
    [ana, ben, cy, dee],
  );
  for (const [key, title, pages] of [
    ["long", "A Long Book", 1000],
    ["short", "A Short Book", 200],
    ["race", "The Race Book", 300],
    ["club", "The Club Read", 400],
  ] as const) {
    books[key] = await db.as(ana, async (q) =>
      (await q<{ id: string }>("select public.upsert_book($1, '{}', null, null, 2020, $2) as id", [title, pages]))[0].id,
    );
  }
  for (const u of [ana, ben, cy, dee, stranger]) {
    shelf[u] = {};
    for (const key of Object.keys(books)) {
      shelf[u][key] = await db.as(u, async (q) =>
        (await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'ebook') returning id", [books[key]]))[0].id,
      );
    }
  }
});

afterAll(async () => {
  await db?.close();
});

describe("pages read", () => {
  it("counts the furthest point only, caps a book at 400 pages a day and ignores imports", async () => {
    await log(ana, "long", 10, "3 days"); // 100 pages
    await log(ana, "long", 5, "3 days"); // back: nothing
    await log(ana, "long", 10, "3 days"); // to where she was: nothing
    await log(ana, "long", 80, "2 days"); // 700 pages, capped at 400
    await log(ana, "short", 50, "2 days", { source: "goodreads" }); // import: nothing
    await log(ana, "short", 60, "2 days"); // only the 10% past the import: 20 pages

    const rows = await pagesIn([ana], "4 days", "36 hours");
    const total = rows.reduce((sum, r) => sum + Number(r.pages), 0);
    expect(total).toBe(100 + 400 + 20);
    expect(new Set(rows.map((r) => String(r.day))).size).toBe(2);
  });

  it("leaves out a log written long after the reading it claims", async () => {
    // Says "3 days ago", recorded now.
    await log(ben, "long", 30, "3 days", { late: true });
    expect(await pagesIn([ben], "4 days")).toHaveLength(0);
  });

  it("gives a finish bonus only when the book took at least two days", async () => {
    await log(cy, "short", 100); // first entry is the finish: nothing at all
    await log(cy, "race", 40, "1 day");
    await log(cy, "race", 100); // a real finish over two days
    await log(dee, "race", 10);
    await log(dee, "race", 100); // all in one day: pages, no bonus
    const rows = await pagesIn([cy, dee], "2 days");
    const finishes = (user: string) => rows.filter((r) => r.user_id === user).reduce((n, r) => n + r.finishes, 0);
    expect(finishes(cy)).toBe(1);
    expect(finishes(dee)).toBe(0);
    expect(rows.filter((r) => r.user_id === dee).reduce((n, r) => n + Number(r.pages), 0)).toBe(300);
  });
});

describe("weekly friend league", () => {
  it("shows nothing until you join, then you and the friends who joined", async () => {
    expect(await league(ana)).toHaveLength(0);
    await join(ana);
    await join(ben);
    await join(stranger);
    const rows = await league(ana);
    expect(rows.map((r) => r.user_id).sort()).toEqual([ana, ben].sort());
    // Cy and Dee haven't joined; the stranger isn't a friend.
    expect((await league(stranger)).map((r) => r.user_id)).toEqual([stranger]);
  });

  it("ranks by pages plus 50 a finish, with days read as its own ranking", async () => {
    await join(cy);
    await log(ana, "race", 50); // 150 pages today
    const rows = await league(ana);
    const mine = rows.find((r) => r.user_id === ana)!;
    const cys = rows.find((r) => r.user_id === cy)!;
    expect(mine.pages).toBeGreaterThanOrEqual(150);
    expect(mine.points).toBe(mine.pages + 50 * mine.finishes);
    expect(mine.days).toBeGreaterThanOrEqual(1);
    // Cy finished the race book today (180 pages + 50).
    expect(cys.points).toBeGreaterThanOrEqual(230);
    expect(rows.every((r) => r.rank >= 1 && r.days_rank >= 1)).toBe(true);
    expect(rows[0].rank).toBe(1);
  });

  it("leaves a friend with a private shelf off other people's boards", async () => {
    await db.as(cy, (q) =>
      q("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [cy]),
    );
    expect((await league(ana)).some((r) => r.user_id === cy)).toBe(false);
    // Cy still sees their own board.
    expect((await league(cy)).some((r) => r.user_id === cy)).toBe(true);
    await db.as(cy, (q) => q("update public.user_settings set shelf_visibility = 'friends_and_clubs' where user_id = $1", [cy]));
  });

  it("leaving takes you off the board", async () => {
    await join(ben, false);
    expect((await league(ana)).some((r) => r.user_id === ben)).toBe(false);
    expect(await league(ben)).toHaveLength(0);
    await join(ben);
  });

  it("settles a finished week once and counts a win toward League champion", async () => {
    // Pretend everyone joined three weeks ago, and Ana read last week.
    await db.admin("update public.user_settings set league_joined_at = now() - interval '21 days' where league_joined_at is not null");
    await log(ana, "club", 25, "7 days"); // 100 pages last week
    await sync(ana);
    const results = await db.as(ana, (q) =>
      q<{ week_start: string; rank: number; points: number; participants: number }>(
        "select * from public.league_results order by week_start desc",
      ),
    );
    expect(results.length).toBeGreaterThanOrEqual(1);
    const last = results[0];
    expect(last.participants).toBeGreaterThanOrEqual(2);
    expect(last.points).toBeGreaterThanOrEqual(100);
    expect(last.rank).toBe(1);
    expect(Number((await board(ana)).league_champion.value)).toBe(1);

    // Settling again changes nothing, and other people can't read your results.
    await sync(ana);
    const again = await db.as(ana, (q) => q("select * from public.league_results"));
    expect(again).toHaveLength(results.length);
    expect(await db.as(stranger, (q) => q("select * from public.league_results where user_id = $1", [ana]))).toHaveLength(0);
  });
});

describe("duels", () => {
  let duelId: string;
  let hal: string;
  let ivy: string;

  beforeAll(async () => {
    // Two friends with nothing logged yet (Ivy is also friends with Cy and Dee).
    hal = await db.createUser("comp-hal@example.com");
    ivy = await db.createUser("comp-ivy@example.com");
    await db.admin(
      "insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted'), ($1, $4, 'accepted')",
      [ivy, hal, cy, dee],
    );
    for (const u of [hal, ivy]) {
      shelf[u] = {};
      for (const key of ["club", "short", "long"]) {
        shelf[u][key] = await db.as(u, async (q) =>
          (await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'ebook') returning id", [books[key]]))[0].id,
        );
      }
    }
  });

  it("only between friends, one at a time per pair", async () => {
    await expect(db.as(ivy, (q) => q("select public.create_duel($1, 'pages', 7)", [stranger]))).rejects.toThrow(/friend/);
    await expect(db.as(ivy, (q) => q("select public.create_duel($1, 'pages', 3)", [hal]))).rejects.toThrow(/one or two weeks/);
    await expect(db.as(ivy, (q) => q("select public.create_duel($1, 'finish')", [hal]))).rejects.toThrow(/pick a book/);
    duelId = await db.as(ivy, async (q) => (await q<{ id: string }>("select public.create_duel($1, 'pages', 7) as id", [hal]))[0].id);
    await expect(db.as(hal, (q) => q("select public.create_duel($1, 'days', 7)", [ivy]))).rejects.toThrow(/already/);

    const [note] = await db.admin<{ kind: string; data: { actor_name: string; metric: string } }>(
      "select kind, data from public.notifications where user_id = $1 and kind = 'duel_challenge'",
      [hal],
    );
    expect(note.data.metric).toBe("pages");
  });

  it("is seen only by the two people in it", async () => {
    expect((await duels(hal)).map((d) => d.id)).toContain(duelId);
    expect(await duels(cy)).toHaveLength(0);
    expect(await db.as(cy, (q) => q("select id, status from public.duels"))).toHaveLength(0);
    // The other side's time zone isn't readable, even by the two people in it.
    expect((await db.as(hal, (q) => q("select id, metric from public.duels"))).length).toBeGreaterThan(0);
    await expect(db.as(hal, (q) => q("select challenger_tz from public.duels"))).rejects.toThrow(/permission denied/);
    await expect(db.as(hal, (q) => q("select * from public.duels"))).rejects.toThrow(/permission denied/);
    // Only the invited friend can answer.
    await expect(db.as(cy, (q) => q("select public.respond_duel($1, true)", [duelId]))).rejects.toThrow(/no longer open/);
    await expect(db.as(ivy, (q) => q("select public.respond_duel($1, true)", [duelId]))).rejects.toThrow(/no longer open/);
  });

  it("starts when accepted, shows the score so far, and is settled when it ends", async () => {
    await db.as(hal, (q) => q("select public.respond_duel($1, true, 'UTC')", [duelId]));
    const logs = [
      await log(hal, "club", 50), // 200 pages after the start
      await log(ivy, "short", 40), // 40% of 200 = 80 pages
    ];
    let [duel] = (await duels(ivy)).filter((d) => d.id === duelId);
    expect(duel.status).toBe("active");
    expect(Number(duel.challenger_score)).toBe(80);
    expect(Number(duel.opponent_score)).toBe(200);
    // One- and two-week duels can't be called off.
    await expect(db.as(ivy, (q) => q("select public.cancel_duel($1)", [duelId]))).rejects.toThrow(/can't be called off/);

    // A week later (move the duel into the past, with its logs).
    await db.admin("update public.duels set starts_at = starts_at - interval '8 days', ends_at = ends_at - interval '8 days' where id = $1", [duelId]);
    await db.admin(
      "update public.progress_events set created_at = created_at - interval '7 days 12 hours', recorded_at = recorded_at - interval '7 days 12 hours' where id = any($1::bigint[])",
      [logs],
    );
    [duel] = (await duels(hal)).filter((d) => d.id === duelId);
    expect(duel.status).toBe("finished");
    expect(duel.winner_id).toBe(hal);
    expect(Number(duel.opponent_score)).toBe(200);

    const results = await db.admin<{ user_id: string; data: { result: string } }>(
      "select user_id, data from public.notifications where kind = 'duel_result' and subject_id = $1",
      [duelId],
    );
    expect(results.find((r) => r.user_id === hal)!.data.result).toBe("won");
    expect(results.find((r) => r.user_id === ivy)!.data.result).toBe("lost");

    await sync(hal);
    expect((await board(hal)).duelist.levels).toEqual([1]);
    expect(Number((await board(ivy)).duelist.value)).toBe(0);
  });

  it("a race to finish a book goes to whoever logs the finish first", async () => {
    const id = await db.as(dee, async (q) =>
      (await q<{ id: string }>("select public.create_duel($1, 'finish', null, $2) as id", [ivy, books.long]))[0].id,
    );
    await db.as(ivy, (q) => q("select public.respond_duel($1, true)", [id]));
    let [duel] = (await duels(dee)).filter((d) => d.id === id);
    expect(duel.status).toBe("active");
    // The score is how far through each reader is.
    await log(ivy, "long", 80);
    [duel] = (await duels(dee)).filter((d) => d.id === id);
    expect(Number(duel.opponent_score)).toBe(80);
    await log(dee, "long", 100);
    [duel] = (await duels(ivy)).filter((d) => d.id === id);
    expect(duel.status).toBe("finished");
    expect(duel.winner_id).toBe(dee);
  });

  it("an invitation can be declined or taken back, quietly", async () => {
    const id = await db.as(ivy, async (q) => (await q<{ id: string }>("select public.create_duel($1, 'days', 14) as id", [cy]))[0].id);
    await db.as(cy, (q) => q("select public.respond_duel($1, false)", [id]));
    expect((await duels(ivy)).some((d) => d.id === id)).toBe(false);
    const again = await db.as(ivy, async (q) => (await q<{ id: string }>("select public.create_duel($1, 'days', 14) as id", [cy]))[0].id);
    await db.as(ivy, (q) => q("select public.cancel_duel($1)", [again]));
    expect((await duels(cy)).some((d) => d.id === again)).toBe(false);
    expect(await db.admin("select 1 from public.notifications where kind = 'duel_result' and subject_id = any($1::uuid[])", [[id, again]])).toHaveLength(0);
  });

  it("Good sport takes five losses and a new challenge", async () => {
    // Three more losses for Ivy on top of the two above, the last of them just now.
    for (let i = 0; i < 3; i++) {
      await db.admin(
        "insert into public.duels (challenger_id, opponent_id, metric, length_days, status, starts_at, ends_at, finished_at, winner_id) values ($2, $1, 'pages', 7, 'finished', now() - interval '8 days', now(), now(), $2)",
        [ivy, hal],
      );
    }
    expect(Number((await board(ivy)).good_sport.value)).toBe(4);
    await db.as(ivy, (q) => q("select public.create_duel($1, 'days', 7)", [hal]));
    expect(Number((await board(ivy)).good_sport.value)).toBe(5);
  });
});

describe("club quests", () => {
  let eve: string;
  let fay: string;
  let gus: string;
  let hal: string;
  let ivy: string;
  let clubId: string;
  let clubBookId: string;
  let meetingId: string;

  beforeAll(async () => {
    eve = await db.createUser("comp-eve@example.com");
    fay = await db.createUser("comp-fay@example.com");
    gus = await db.createUser("comp-gus@example.com");
    hal = await db.createUser("comp-quest-hal@example.com");
    ivy = await db.createUser("comp-quest-ivy@example.com");
    for (const u of [eve, fay, gus]) {
      shelf[u] = {};
      for (const key of ["club", "long"]) {
        shelf[u][key] = await db.as(u, async (q) =>
          (await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'ebook') returning id", [books[key]]))[0].id,
        );
      }
    }
    clubId = await db.as(eve, async (q) => (await q<{ id: string }>("select public.create_club('Questers') as id"))[0].id);
    const [{ code }] = await db.as(eve, (q) =>
      q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
    );
    for (const u of [fay, gus]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
    // An old club, so this month's target isn't scaled down.
    await db.admin("update public.clubs set created_at = now() - interval '90 days' where id = $1", [clubId]);
  });

  it("starts a pages quest for the month, sized to the club", async () => {
    const rows = await quests(eve, clubId);
    const pages = rows.find((r) => r.kind === "pages")!;
    expect(pages.target).toBe(900);
    expect(pages.progress).toBe(0);
    expect(pages.completed_at).toBeNull();
    // Not for people outside the club.
    expect(await quests(dee, clubId)).toHaveLength(0);
    expect(await db.as(dee, (q) => q("select * from public.club_quests where club_id = $1", [clubId]))).toHaveLength(0);
  });

  it("completes when the club gets there, tells the members and credits who helped", async () => {
    const [{ id }] = await db.admin<{ id: string }>("select id from public.club_quests where club_id = $1 and kind = 'pages'", [clubId]);
    await log(gus, "long", 40); // 400 pages
    await log(fay, "long", 30); // 300 pages
    await db.admin("update public.club_quests set checked_at = null where id = $1", [id]);
    let quest = (await quests(gus, clubId)).find((r) => r.id === id)!;
    expect(quest.progress).toBe(700);
    expect(quest.my_pages).toBe(400);
    expect(quest.completed_at).toBeNull();

    await log(eve, "long", 20); // 200 more: 900
    await db.admin("update public.club_quests set checked_at = null where id = $1", [id]);
    quest = (await quests(gus, clubId)).find((r) => r.id === id)!;
    expect(quest.completed_at).not.toBeNull();
    expect(quest.helped).toBe(true);
    expect(quest.my_pages).toBe(400);

    const notes = await db.admin<{ user_id: string }>("select user_id from public.notifications where kind = 'club_quest' and subject_id = $1", [id]);
    expect(notes.map((n) => n.user_id).sort()).toEqual([eve, fay, gus].sort());

    await sync(gus);
    expect((await board(gus)).quest_party.levels).toEqual([1]);
    // The seal stays listed, and more reading doesn't change it.
    await log(eve, "long", 30);
    const seal = (await quests(eve, clubId)).find((r) => r.id === id)!;
    expect(seal.completed_at).not.toBeNull();
    expect(seal.progress).toBe(900);
  });

  it("halfway together is decided when the meeting starts", async () => {
    [{ id: clubBookId }] = await db.as(eve, (q) =>
      q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [clubId, books.club]),
    );
    [{ id: meetingId }] = await db.as(eve, (q) =>
      q<{ id: string }>(
        "insert into public.meetings (club_id, club_book_id, title, starts_at, timezone) values ($1, $2, 'Club night', now() + interval '3 days', 'UTC') returning id",
        [clubId, clubBookId],
      ),
    );
    // Two more members who aren't reading it: one only wants to, one gave up after a start.
    // Neither counts as a reader, so neither holds the club back.
    const [{ code }] = await db.as(eve, (q) =>
      q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
    );
    for (const u of [hal, ivy]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
    await db.as(hal, (q) => q("insert into public.user_books (book_id, status, format) values ($1, 'want_to_read', 'ebook')", [books.club]));
    shelf[ivy] = {
      club: await db.as(ivy, async (q) =>
        (await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'ebook') returning id", [books.club]))[0].id,
      ),
    };
    await log(ivy, "club", 12);
    await db.as(ivy, (q) => q("update public.user_books set status = 'did_not_finish' where id = $1", [shelf[ivy].club]));

    await log(fay, "club", 50);
    let half = (await quests(eve, clubId)).find((r) => r.kind === "halfway")!;
    expect(half.participants).toBe(3);
    expect(half.progress).toBe(1);
    await log(eve, "club", 60);
    await log(gus, "club", 55);
    await db.admin("update public.club_quests set checked_at = null where id = $1", [half.id]);
    half = (await quests(eve, clubId)).find((r) => r.kind === "halfway")!;
    expect(half.progress).toBe(3);
    expect(half.completed_at).toBeNull();

    // The meeting starts.
    await db.admin("update public.club_quests set starts_at = now() - interval '4 days' where id = $1", [half.id]);
    await db.admin("update public.meetings set starts_at = now() where id = $1", [meetingId]);
    half = (await quests(fay, clubId)).find((r) => r.id === half.id)!;
    expect(half.completed_at).not.toBeNull();
    expect(half.helped).toBe(true);
    // Only the three who read it are credited.
    const credited = await db.admin<{ user_id: string }>("select user_id from public.club_quest_members where quest_id = $1", [half.id]);
    expect(credited.map((c) => c.user_id).sort()).toEqual([eve, fay, gus].sort());
    expect((await quests(hal, clubId)).find((r) => r.id === half.id)!.helped).toBe(false);
  });

  it("a quest that wasn't reached goes away without a word", async () => {
    const [{ id }] = await db.admin<{ id: string }>(
      "insert into public.club_quests (club_id, kind, month, target, starts_at, ends_at) values ($1, 'pages', '2020-01-01', 100000, now() - interval '40 days', now() - interval '10 days') returning id",
      [clubId],
    );
    expect((await quests(eve, clubId)).some((r) => r.id === id)).toBe(false);
    expect(await db.admin("select 1 from public.notifications where subject_id = $1", [id])).toHaveLength(0);
    const [row] = await db.admin<{ settled_at: string | null; completed_at: string | null }>("select settled_at, completed_at from public.club_quests where id = $1", [id]);
    expect(row.settled_at).not.toBeNull();
    expect(row.completed_at).toBeNull();
  });

  it("a member with a private shelf isn't counted", async () => {
    await db.as(fay, (q) =>
      q("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [fay]),
    );
    const [{ n }] = await db.admin<{ n: string }>("select count(*) as n from app.quest_members($1)", [clubId]);
    expect(Number(n)).toBe(4);
    await db.as(fay, (q) => q("update public.user_settings set shelf_visibility = 'friends_and_clubs' where user_id = $1", [fay]));
  });

  it("credits the leader at meeting time, and finishes within the hour", async () => {
    // When the meeting started, Eve (60%) led Gus (55%) and Fay (50%).
    expect(Number((await board(eve)).pace_setter.value)).toBe(1);
    expect(Number((await board(gus)).pace_setter.value)).toBe(0);
    await log(eve, "club", 100);
    await log(gus, "club", 100);
    expect(Number((await board(eve)).photo_finish.value)).toBe(1);
    expect(Number((await board(gus)).photo_finish.value)).toBe(1);
    expect(Number((await board(fay)).photo_finish.value)).toBe(0);
  });
});
