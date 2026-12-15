import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let me: string;
let friend: string;
let privateFriend: string;
let stranger: string;

interface Loved {
  match_key: string;
  book_id: string;
  title: string;
  lovers: { username: string; rating: number }[];
  lover_count: number;
  average_rating: string;
  moods: string[];
}

async function book(title: string, authors: string[], openLibraryId: string | null = null) {
  const [row] = await db.admin<{ id: string }>(
    "insert into public.books (title, authors, open_library_id) values ($1, $2, $3) returning id",
    [title, authors, openLibraryId],
  );
  return row.id;
}

async function rate(user: string, bookId: string, rating: number | null, moods: string[] = [], status = "finished") {
  await db.as(user, (q) =>
    q("insert into public.user_books (book_id, status, rating, moods) values ($1, $2, $3, $4)", [
      bookId,
      status,
      rating,
      moods,
    ]),
  );
}

const loved = (user: string) => db.as(user, (q) => q<Loved>("select * from public.friends_loved(20)"));

beforeAll(async () => {
  db = await createTestDb();
  me = await db.createUser("dv-me@example.com");
  friend = await db.createUser("dv-friend@example.com");
  privateFriend = await db.createUser("dv-private@example.com");
  stranger = await db.createUser("dv-stranger@example.com");
  for (const other of [friend, privateFriend]) {
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [
      me,
      other,
    ]);
  }
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [
    privateFriend,
  ]);
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone')", [stranger]);
});

afterAll(async () => {
  await db?.close();
});

describe("friends_loved", () => {
  it("suggests books friends rated 4 stars or more, with who loved them", async () => {
    const piranesi = await book("Piranesi", ["Susanna Clarke"], "OL20893680W");
    await rate(friend, piranesi, 9, ["mysterious", "reflective"]);
    const rows = await loved(me);
    expect(rows.map((r) => r.title)).toContain("Piranesi");
    const row = rows.find((r) => r.title === "Piranesi")!;
    expect(row.lover_count).toBe(1);
    expect(row.lovers[0].rating).toBe(9);
    expect(Number(row.average_rating)).toBe(4.5);
    expect(row.moods).toEqual(["mysterious", "reflective"]);
  });

  it("skips low ratings, private shelves and strangers", async () => {
    const meh = await book("Meh Book", ["A Writer"]);
    await rate(friend, meh, 6);
    const secret = await book("Secret Favourite", ["B Writer"]);
    await rate(privateFriend, secret, 10);
    const open = await book("Stranger Pick", ["C Writer"]);
    await rate(stranger, open, 10);
    const titles = (await loved(me)).map((r) => r.title);
    expect(titles).not.toContain("Meh Book");
    expect(titles).not.toContain("Secret Favourite");
    expect(titles).not.toContain("Stranger Pick");
  });

  it("skips books I already have, in any edition", async () => {
    const theirs = await book("The Hobbit", ["J. R. R. Tolkien"], "OL262758W");
    await rate(friend, theirs, 10);
    // My copy is another edition with no work id; the title key still matches.
    const mine = await book("The Hobbit: or There and Back Again", ["J.R.R. Tolkien"]);
    await rate(me, mine, null, [], "want_to_read");
    expect((await loved(me)).map((r) => r.title)).not.toContain("The Hobbit");
  });

  it("skips books I said are not for me", async () => {
    const dune = await book("Dune", ["Frank Herbert"], "OL893415W");
    await rate(friend, dune, 8);
    expect((await loved(me)).map((r) => r.title)).toContain("Dune");
    await db.as(me, (q) =>
      q("insert into public.discovery_dismissals (item_key, title) values ('ol:OL893415W', 'Dune')"),
    );
    expect((await loved(me)).map((r) => r.title)).not.toContain("Dune");
  });

  it("keeps each reader's dismissals private", async () => {
    const rows = await db.as(friend, (q) => q("select * from public.discovery_dismissals"));
    expect(rows).toEqual([]);
  });
});

describe("book_reader_stats", () => {
  it("needs three other settled readers who share their shelf, for the average and for moods", async () => {
    const b = await book("Small Book", ["D Writer"]);
    const settled = (user: string) =>
      db.admin("update public.profiles set created_at = now() - interval '30 days' where id = $1", [user]);
    const third = await db.createUser("dv-third@example.com");
    const fresh = await db.createUser("dv-fresh@example.com");
    for (const u of [me, friend, stranger, privateFriend, third]) await settled(u);
    type Stats = { ratings_count: number; average_rating: string | null; readers: number; moods: string[]; pace: string | null };
    const stats = async () => (await db.as(me, (q) => q<Stats>("select * from public.book_reader_stats($1)", [b])))[0];

    await rate(friend, b, 10, ["funny"]);
    await rate(stranger, b, 8, ["funny"]);
    // My own rating, a private shelf and a brand-new account don't count toward anything.
    await rate(me, b, 2, ["funny"]);
    await rate(privateFriend, b, 6, ["funny"]);
    await rate(fresh, b, 6, ["funny"]);
    let s = await stats();
    expect(s.ratings_count).toBe(2);
    expect(s.average_rating).toBeNull();
    expect(s.moods).toEqual([]);
    expect(s.readers).toBe(5);

    await rate(third, b, 6, ["funny"]);
    s = await stats();
    expect(s.ratings_count).toBe(3);
    expect(Number(s.average_rating)).toBe(4);
    expect(s.moods).toEqual(["funny"]);
  });
});

describe("set_book_subjects", () => {
  it("keeps known genres only, and only fills a book once", async () => {
    const b = await book("Genre Test", ["E Writer"]);
    await db.asServer((q) => q("select public.set_book_subjects($1, $2)", [b, ["fantasy", "made-up", "romance"]]));
    let [row] = await db.admin<{ subjects: string[] }>("select subjects from public.books where id = $1", [b]);
    expect(row.subjects).toEqual(["fantasy", "romance"]);
    await db.asServer((q) => q("select public.set_book_subjects($1, $2)", [b, ["horror"]]));
    [row] = await db.admin("select subjects from public.books where id = $1", [b]);
    expect(row.subjects).toEqual(["fantasy", "romance"]);
  });

  it("is for the server only", async () => {
    const b = await book("Genre Locked", ["E Writer"]);
    await expect(db.as(me, (q) => q("select public.set_book_subjects($1, '{horror}')", [b]))).rejects.toThrow();
    const [row] = await db.admin<{ subjects: string[] }>("select subjects from public.books where id = $1", [b]);
    expect(row.subjects).toEqual([]);
  });
});

describe("club_wants", () => {
  it("lists club wishlist overlaps I don't have", async () => {
    const clubId = await db.as(
      me,
      async (q) => (await q<{ id: string }>("select public.create_club('Discoverers') as id"))[0].id,
    );
    const [{ code }] = await db.as(me, (q) =>
      q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [
        clubId,
      ]),
    );
    const a = await db.createUser("dv-a@example.com");
    const b = await db.createUser("dv-b@example.com");
    for (const u of [a, b]) {
      await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
      await db.as(u, (q) => q("insert into public.club_wishlists (club_id) values ($1)", [clubId]));
    }
    const wanted = await book("Circe", ["Madeline Miller"], "OL19740094W");
    for (const u of [a, b]) await rate(u, wanted, null, [], "want_to_read");
    const rows = await db.as(me, (q) =>
      q<{ title: string; club_name: string; wanted_count: number }>("select * from public.club_wants(20)"),
    );
    expect(rows).toEqual([expect.objectContaining({ title: "Circe", club_name: "Discoverers", wanted_count: 2 })]);
  });
});

describe("reader_tastes", () => {
  it("saves my answers, keeps them private and checks genres", async () => {
    await db.as(me, (q) =>
      q(
        `insert into public.reader_tastes (genres, avoid_genres, max_pages, loved)
         values ('{fantasy,mystery}', '{horror}', 500, '[{"title":"Piranesi","authors":["Susanna Clarke"]}]')`,
      ),
    );
    const [mine] = await db.as(me, (q) =>
      q<{ genres: string[]; max_pages: number }>("select * from public.reader_tastes"),
    );
    expect(mine.genres).toEqual(["fantasy", "mystery"]);
    expect(mine.max_pages).toBe(500);
    expect(await db.as(friend, (q) => q("select * from public.reader_tastes"))).toEqual([]);
    await expect(
      db.as(friend, (q) => q("insert into public.reader_tastes (user_id, genres) values ($1, '{}')", [me])),
    ).rejects.toThrow();
    await expect(
      db.as(friend, (q) => q("insert into public.reader_tastes (genres) values ('{not-a-genre}')")),
    ).rejects.toThrow();
  });
});

describe("Not now", () => {
  it("hides a suggestion only until the date passes", async () => {
    const b = await book("Later Book", ["F Writer"], "OL1000001W");
    await rate(friend, b, 9);
    await db.as(me, (q) =>
      q(
        "insert into public.discovery_dismissals (item_key, title, until) values ('ol:OL1000001W', 'Later Book', now() + interval '30 days')",
      ),
    );
    expect((await loved(me)).map((r) => r.title)).not.toContain("Later Book");
    await db.as(me, (q) =>
      q("update public.discovery_dismissals set until = now() - interval '1 day' where item_key = 'ol:OL1000001W'"),
    );
    expect((await loved(me)).map((r) => r.title)).toContain("Later Book");
  });
});

describe("people_signals", () => {
  it("shows which friends want or loved a book, never private shelves or strangers", async () => {
    const b = await book("Shared Want", ["G Writer"], "OL1000002W");
    await rate(friend, b, null, [], "want_to_read");
    await rate(privateFriend, b, null, [], "want_to_read");
    await rate(stranger, b, null, [], "want_to_read");
    const rows = await db.as(me, (q) =>
      q<{ match_key: string; wants: { username: string }[]; loved: unknown[] }>(
        "select * from public.people_signals() where match_key = 'ol:OL1000002W'",
      ),
    );
    expect(rows).toHaveLength(1);
    expect(rows[0].wants).toHaveLength(1);
    expect(rows[0].loved).toEqual([]);
    const loves = await db.as(me, (q) =>
      q<{ loved: { rating: number }[] }>("select * from public.people_signals() where match_key = 'ol:OL893415W'"),
    );
    expect(loves[0].loved[0].rating).toBe(8);
  });
});

describe("Not for me reasons", () => {
  it("saves a reason with known genres only", async () => {
    await db.as(me, (q) =>
      q(
        "insert into public.discovery_dismissals (item_key, title, reason, genres, pages) values ('ol:OL1000009W', 'Long Book', 'length', '{fantasy}', 900)",
      ),
    );
    const [row] = await db.as(me, (q) =>
      q<{ reason: string; pages: number }>(
        "select reason, pages from public.discovery_dismissals where item_key = 'ol:OL1000009W'",
      ),
    );
    expect(row).toEqual({ reason: "length", pages: 900 });
    await expect(
      db.as(me, (q) =>
        q("insert into public.discovery_dismissals (item_key, reason) values ('ol:OL1000010W', 'boring')"),
      ),
    ).rejects.toThrow();
    await expect(
      db.as(me, (q) =>
        q("insert into public.discovery_dismissals (item_key, genres) values ('ol:OL1000011W', '{not-a-genre}')"),
      ),
    ).rejects.toThrow();
  });
});

describe("Picked for you", () => {
  beforeAll(async () => {
    for (const u of [me, friend, stranger]) {
      await db.admin("update public.profiles set created_at = now() - interval '40 days' where id = $1", [u]);
    }
  });

  async function claimAsServer(user: string): Promise<boolean> {
    await db.admin("begin");
    try {
      await db.admin("set local role service_role");
      const [row] = await db.admin<{ ok: boolean }>("select public.claim_reader_picks($1) as ok", [user]);
      await db.admin("commit");
      return row.ok;
    } catch (error) {
      await db.admin("rollback");
      throw error;
    }
  }

  it("lets only the server claim a call, and readers only read their own picks", async () => {
    await expect(db.as(me, (q) => q("select public.claim_reader_picks($1)", [me]))).rejects.toThrow();
    await expect(db.as(null, (q) => q("select public.claim_reader_picks($1)", [me]))).rejects.toThrow();
    await expect(db.as(me, (q) => q("select * from public.picks_usage"))).rejects.toThrow();
    await expect(
      db.as(me, (q) => q("insert into public.reader_picks (user_id, picks) values ($1, '[]')", [me])),
    ).rejects.toThrow();

    expect(await claimAsServer(me)).toBe(true);
    await db.admin(
      'update public.reader_picks set picks = \'[{"title":"Piranesi"}]\', made_at = now() where user_id = $1',
      [me],
    );
    const mine = await db.as(me, (q) => q<{ picks: unknown[] }>("select picks from public.reader_picks"));
    expect(mine).toHaveLength(1);
    expect(await db.as(friend, (q) => q("select * from public.reader_picks"))).toEqual([]);
  });

  it("allows one try a day and a fresh list weekly, sooner after a finished book", async () => {
    // Tried just now (previous test): no second call today.
    expect(await claimAsServer(me)).toBe(false);
    // A day later, but the list is still fresh and nothing new was finished.
    await db.admin("update public.reader_picks set tried_at = now() - interval '25 hours' where user_id = $1", [me]);
    expect(await claimAsServer(me)).toBe(false);
    // Finishing a book makes a fresh list due.
    const b = await book("Fresh Finish", ["H Writer"], "OL1000012W");
    await rate(me, b, 8);
    expect(await claimAsServer(me)).toBe(true);
    // A week later, due again without a new book.
    await db.admin(
      "update public.reader_picks set tried_at = now() - interval '8 days', made_at = now() - interval '8 days' where user_id = $1",
      [me],
    );
    await db.admin("update public.user_books set updated_at = now() - interval '9 days' where user_id = $1", [me]);
    expect(await claimAsServer(me)).toBe(true);
  });

  it("is off for a reader who switched it off: no claim, no list kept", async () => {
    const setSwitch = (on: boolean) =>
      db.as(stranger, (q) =>
        q(
          "insert into public.user_settings (weekly_picks) values ($1) on conflict (user_id) do update set weekly_picks = excluded.weekly_picks",
          [on],
        ),
      );
    const saveList = () =>
      db.admin(
        'update public.reader_picks set picks = \'[{"title":"Piranesi"}]\', basis = 12, made_at = now() where user_id = $1',
        [stranger],
      );
    const myList = () => db.as(stranger, (q) => q("select picks, basis, made_at from public.reader_picks"));
    const callsToday = async () =>
      (await db.admin<{ calls: number }>("select calls from public.picks_usage where day = current_date"))[0]?.calls;

    // On unless switched off: the claim goes through and a list is saved.
    expect(await claimAsServer(stranger)).toBe(true);
    await saveList();
    expect(await myList()).toHaveLength(1);

    // Switching it off empties the list at once.
    await setSwitch(false);
    expect(await myList()).toEqual([{ picks: [], basis: 0, made_at: null }]);

    // No claim while it's off, even when one is due, and nothing is counted against the caps.
    await db.admin("update public.reader_picks set tried_at = now() - interval '2 days' where user_id = $1", [stranger]);
    const before = await callsToday();
    expect(await claimAsServer(stranger)).toBe(false);
    expect(await callsToday()).toBe(before);

    // A request that was already on its way to Claude can't save a list either.
    await saveList();
    expect(await myList()).toEqual([{ picks: [], basis: 0, made_at: null }]);

    // Saving another setting leaves the switch alone.
    await db.as(stranger, (q) => q("update public.user_settings set theme = 'paper'"));
    expect(await claimAsServer(stranger)).toBe(false);

    // Back on: a list is due again. Flipping the switch doesn't buy a second try the same day.
    await setSwitch(true);
    expect(await claimAsServer(stranger)).toBe(true);
    await setSwitch(false);
    await setSwitch(true);
    expect(await claimAsServer(stranger)).toBe(false);
  });

  it("waits three days for a new account, and keeps the last 15 daily calls for older ones", async () => {
    const newcomer = await db.createUser("dv-newcomer@example.com");
    expect(await claimAsServer(newcomer)).toBe(false);
    expect(await db.admin("select 1 from public.reader_picks where user_id = $1", [newcomer])).toHaveLength(0);
    await db.admin("update public.profiles set created_at = now() - interval '5 days' where id = $1", [newcomer]);
    const today = await db.admin<{ calls: number }>("select calls from public.picks_usage where day = current_date");
    const saved = today[0]?.calls ?? 0;
    await db.admin(
      "insert into public.picks_usage (day, calls) values (current_date, 35) on conflict (day) do update set calls = 35",
    );
    expect(await claimAsServer(newcomer)).toBe(false);
    await db.admin("update public.picks_usage set calls = 34 where day = current_date");
    expect(await claimAsServer(newcomer)).toBe(true);
    await db.admin("update public.picks_usage set calls = $1 where day = current_date", [saved]);
  });

  it("stops everyone at 50 calls a day and 400 a month", async () => {
    await db.admin("update public.picks_usage set calls = 50 where day = current_date");
    expect(await claimAsServer(friend)).toBe(false);
    await db.admin("update public.picks_usage set calls = 10 where day = current_date");
    await db.admin(
      "insert into public.picks_usage (day, calls) values (date_trunc('month', current_date)::date - 1, 999)",
    );
    expect(await claimAsServer(friend)).toBe(true);
    await db.admin(
      "insert into public.picks_usage (day, calls) values (date_trunc('month', current_date)::date, 400) on conflict (day) do update set calls = public.picks_usage.calls + 400",
    );
    expect(await claimAsServer(stranger)).toBe(false);
  });
});
