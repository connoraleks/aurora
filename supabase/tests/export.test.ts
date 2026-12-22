import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// "Download my data" (src/app/api/v1/me/export/route.ts) reads as the signed-in reader. These
// are the reads it added for the newer features: each has to work for the reader and hand a
// stranger nothing.

let db: TestDb;
let reader: string;
let rival: string;
let stranger: string;
let copy: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("export-reader@example.com");
  rival = await db.createUser("export-rival@example.com");
  stranger = await db.createUser("export-stranger@example.com");
  const [{ id: book }] = await db.admin<{ id: string }>(
    "insert into public.books (title, authors, page_count) values ('A Long Race', '{An Author}', 300) returning id",
  );
  copy = await db.as(reader, async (q) => (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [book]))[0].id);

  // One duel that ended long ago (my_duels() has dropped it), one on a book, one still open.
  await db.admin(
    `insert into public.duels (challenger_id, opponent_id, metric, length_days, status, created_at, starts_at, ends_at, finished_at, challenger_score, opponent_score, winner_id)
     values ($1, $2, 'pages', 7, 'finished', now() - interval '200 days', now() - interval '199 days', now() - interval '192 days', now() - interval '192 days', 120, 80, $1)`,
    [reader, rival],
  );
  await db.admin(
    "insert into public.duels (challenger_id, opponent_id, metric, book_id, status, created_at) values ($2, $1, 'finish', $3, 'declined', now() - interval '90 days')",
    [reader, rival, book],
  );
  await db.admin("insert into public.duels (challenger_id, opponent_id, metric, length_days) values ($1, $2, 'days', 14)", [reader, rival]);
  // And one the reader has no part in.
  await db.admin("insert into public.duels (challenger_id, opponent_id, metric, length_days) values ($1, $2, 'pages', 7)", [rival, stranger]);
});

afterAll(async () => {
  await db.close();
});

describe("download my data", () => {
  const DUEL_COLUMNS =
    "d.metric, d.length_days, d.status, d.created_at, d.starts_at, d.ends_at, d.finished_at, d.challenger_id, d.opponent_id, d.challenger_score, d.opponent_score, d.winner_id, b.title as book_title";
  const duelsOf = (user: string) =>
    db.as(user, (q) =>
      q<{ status: string; metric: string; challenger_id: string; challenger_score: string | null; winner_id: string | null; book_title: string | null }>(
        `select ${DUEL_COLUMNS} from public.duels d left join public.books b on b.id = d.book_id where $1 in (d.challenger_id, d.opponent_id) order by d.created_at`,
        [user],
      ),
    );

  it("holds every duel the reader was in, however old", async () => {
    const rows = await duelsOf(reader);
    expect(rows.map((r) => [r.metric, r.status])).toEqual([
      ["pages", "finished"],
      ["finish", "declined"],
      ["days", "pending"],
    ]);
    expect(Number(rows[0].challenger_score)).toBe(120);
    expect(rows[0].winner_id).toBe(reader);
    expect(rows[1].book_title).toBe("A Long Race");
    // The app's own list has let go of the old ones.
    const recent = await db.as(reader, (q) => q<{ status: string }>("select * from public.my_duels()"));
    expect(recent.map((r) => r.status)).toEqual(["pending"]);
  });

  it("gives a stranger no one else's duels, and no one every column", async () => {
    expect((await duelsOf(stranger)).map((r) => r.challenger_id)).toEqual([rival]);
    const all = await db.as(stranger, (q) => q<{ id: string }>("select id from public.duels"));
    expect(all).toHaveLength(1);
    // Each side's time zone stays in the database, so the export has to name its columns.
    await expect(db.as(reader, (q) => q("select * from public.duels"))).rejects.toThrow(/permission denied/);
  });

  it("can read the reader's own tags, marks, timer, buddy reads and notes", async () => {
    await db.as(reader, (q) => q("insert into public.book_tags (user_book_id, tag) values ($1, 'cozy')", [copy]));
    const mine = await db.as(reader, async (q) => ({
      tags: await q<{ tag: string }>("select tag, user_book_id, created_at from public.book_tags where user_id = $1", [reader]),
      marks: await q("select kind, book_title, chapter_title, chapter_index, char_offset, length, color, excerpt, note, context, created_at, updated_at from public.annotations where user_id = $1 and deleted_at is null", [reader]),
      timer: await q("select user_book_id, started_at, paused_at, paused_seconds from public.reading_timers where user_id = $1", [reader]),
      buddies: await q(
        "select m.status, m.role, m.created_at, m.responded_at, r.created_at, r.starts_on, r.ends_on, r.ended_at from public.buddy_read_members m join public.buddy_reads r on r.id = m.buddy_read_id where m.user_id = $1",
        [reader],
      ),
      notes: await q("select id, kind, percent, body, created_at, reached_at, outcome, author_id, recipient_id from public.friend_notes where recipient_id = $1 or author_id = $1", [reader]),
      sent: await q<{ sent: unknown[] }>("select public.sent_friend_notes() as sent"),
    }));
    expect(mine.tags.map((t) => t.tag)).toEqual(["cozy"]);
    expect([mine.marks, mine.timer, mine.buddies, mine.notes].map((rows) => rows.length)).toEqual([0, 0, 0, 0]);
    expect(mine.sent[0].sent).toEqual([]);

    const others = await db.as(stranger, (q) => q("select tag from public.book_tags where user_id = $1", [reader]));
    expect(others).toEqual([]);
  });
});
