import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// Security scan 2026-12-15, the low findings fixed in 20270126000100_low_findings.sql.

let db: TestDb;
let owner: string; // club owner
let admin: string; // club admin
let member: string;
let other: string; // a second member
let clubId: string;
let bookId: string;
let clubBookId: string;

async function invite(role: "member" | "admin") {
  const [row] = await db.as(owner, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, role) values ($1, $2) returning code", [clubId, role]),
  );
  return row.code;
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("lf-owner@example.com");
  admin = await db.createUser("lf-admin@example.com");
  member = await db.createUser("lf-member@example.com");
  other = await db.createUser("lf-other@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Low Club') as id"))[0].id);
  const adminCode = await invite("admin");
  await db.as(admin, (q) => q("select public.redeem_club_invite($1)", [adminCode]));
  for (const u of [member, other]) {
    const code = await invite("member");
    await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
  }
  bookId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.upsert_book('Low Book', '{A Writer}') as id"))[0].id);
  clubBookId = await db.as(owner, async (q) =>
    (
      await q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [
        clubId,
        bookId,
      ])
    )[0].id,
  );
});

afterAll(async () => {
  await db?.close();
});

describe("meetings (F18)", () => {
  it("get an id from the server, and a cancelled one only clears its own notifications", async () => {
    const chosen = "11111111-1111-4111-8111-111111111111";
    const [row] = await db.as(owner, (q) =>
      q<{ id: string }>(
        "insert into public.meetings (id, club_id, title, starts_at, timezone) values ($1, $2, 'Soon', now() + interval '3 days', 'UTC') returning id",
        [chosen, clubId],
      ),
    );
    expect(row.id).not.toBe(chosen);
    await expect(
      db.as(owner, (q) => q("update public.meetings set id = $1 where id = $2 returning id", [chosen, row.id])),
    ).resolves.toEqual([{ id: row.id }]);

    // Something else that happens to share the meeting's id survives its cancellation.
    await db.admin("insert into public.notifications (user_id, kind, club_id, subject_id) values ($1, 'reply', $2, $3)", [
      member,
      clubId,
      row.id,
    ]);
    const kinds = async () =>
      (await db.admin<{ kind: string }>("select kind from public.notifications where user_id = $1 and subject_id = $2 order by kind", [member, row.id])).map(
        (r) => r.kind,
      );
    expect(await kinds()).toEqual(["meeting_new", "reply"]);
    await db.as(owner, (q) => q("delete from public.meetings where id = $1", [row.id]));
    expect(await kinds()).toEqual(["reply"]);
  });
});

describe("confirm_import_match (F19)", () => {
  it("only puts plain names on the shared book", async () => {
    const [{ id: book }] = await db.admin<{ id: string }>(
      "insert into public.books (title, authors) values ('三体', '{刘慈欣}') returning id",
    );
    const [{ id: entry }] = await db.as(member, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'finished') returning id", [book]),
    );
    const confirm = async (authors: unknown) => {
      await db.admin("update public.user_books set needs_check = true, import_original = $2 where id = $1", [
        entry,
        JSON.stringify({ title: "三体", authors }),
      ]);
      await db.as(member, (q) => q("select public.confirm_import_match($1)", [entry]));
      return (await db.admin<{ authors: string[] }>("select authors from public.books where id = $1", [book]))[0].authors;
    };
    expect(await confirm(["Visit https://spam.example"])).toEqual(["刘慈欣"]);
    expect(await confirm(["A".repeat(101)])).toEqual(["刘慈欣"]);
    expect(await confirm("Cixin Liu")).toEqual(["刘慈欣"]);
    expect(await confirm(["Cixin Liu", "Ken Liu"])).toEqual(["Cixin Liu", "Ken Liu"]);
  });
});

describe("reports (F30)", () => {
  it("are stamped with the time they were sent, 20 a day per reader", async () => {
    const reporter = await db.createUser("lf-reporter@example.com");
    const subjects: string[] = [];
    for (let i = 0; i < 21; i++) subjects.push(await db.createUser(`lf-subject-${i}@example.com`));
    const report = (subject: string, createdAt?: string) =>
      db.as(reporter, (q) =>
        q<{ created_at: Date }>(
          createdAt
            ? "insert into public.reports (subject_type, subject_id, reason, created_at) values ('user', $1, 'spam', $2) returning created_at"
            : "insert into public.reports (subject_type, subject_id, reason) values ('user', $1, 'spam') returning created_at",
          createdAt ? [subject, createdAt] : [subject],
        ),
      );
    const [first] = await report(subjects[0], "2099-01-01T00:00:00Z");
    expect(first.created_at.getUTCFullYear()).toBeLessThan(2099);
    for (const s of subjects.slice(1, 20)) await report(s);
    await expect(report(subjects[20])).rejects.toThrow(/a lot of reports/);
  });
});

describe("blocks and club admins (F35, F41)", () => {
  it("a member who blocks an admin can't hide their posts from that admin", async () => {
    const [{ id: commentId }] = await db.as(member, (q) =>
      q<{ id: string }>("insert into public.comments (club_book_id, body, anchor_percent) values ($1, 'Rude words', 0) returning id", [
        clubBookId,
      ]),
    );
    const [{ id: pollId }] = await db.as(member, (q) =>
      q<{ id: string }>("select public.create_poll($1, 'Rude poll?', array['Yes', 'No']) as id", [clubId]),
    );
    await db.as(member, (q) => q("insert into public.blocks (blocked_id) values ($1)", [admin]));
    await db.as(member, (q) => q("insert into public.blocks (blocked_id) values ($1)", [other]));

    // The admin still sees, and can hide, the comment and the poll.
    expect(await db.as(admin, (q) => q("select id from public.comments where id = $1", [commentId]))).toHaveLength(1);
    expect(await db.as(admin, (q) => q("select id from public.polls where id = $1", [pollId]))).toHaveLength(1);
    expect(await db.as(admin, (q) => q("select id from public.poll_options where poll_id = $1", [pollId]))).toHaveLength(2);
    expect(
      await db.as(admin, (q) => q("update public.comments set hidden_at = now() where id = $1 returning id", [commentId])),
    ).toHaveLength(1);
    // A member they blocked doesn't.
    expect(await db.as(other, (q) => q("select id from public.comments where id = $1", [commentId]))).toHaveLength(0);
    expect(await db.as(other, (q) => q("select id from public.polls where id = $1", [pollId]))).toHaveLength(0);
    expect(await db.as(other, (q) => q("select id from public.poll_options where poll_id = $1", [pollId]))).toHaveLength(0);
    await db.admin("delete from public.blocks where blocker_id = $1", [member]);
    await db.admin("delete from public.comments where id = $1", [commentId]);
  });

  it("a poll or nomination from someone you blocked stays out of your sight", async () => {
    const [{ id: pollId }] = await db.as(other, (q) =>
      q<{ id: string }>("select public.create_poll($1, 'Snacks?', array['Chips', 'Cake']) as id", [clubId]),
    );
    const [{ id: roundId }] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.book_rounds (club_id, title) values ($1, 'Next') returning id", [clubId]),
    );
    const [{ id: nominationId }] = await db.as(other, (q) =>
      q<{ id: string }>("insert into public.round_nominations (round_id, book_id, pitch) values ($1, $2, 'Read it') returning id", [
        roundId,
        bookId,
      ]),
    );
    const sees = async () => ({
      poll: (await db.as(member, (q) => q("select id from public.polls where id = $1", [pollId]))).length,
      nomination: (await db.as(member, (q) => q("select id from public.round_nominations where id = $1", [nominationId]))).length,
    });
    expect(await sees()).toEqual({ poll: 1, nomination: 1 });
    await db.as(member, (q) => q("insert into public.blocks (blocked_id) values ($1)", [other]));
    expect(await sees()).toEqual({ poll: 0, nomination: 0 });
    await db.admin("delete from public.blocks where blocker_id = $1", [member]);
  });
});

describe("collection_books (F40)", () => {
  it("can't be pointed at someone else's book", async () => {
    const [{ id: mine }] = await db.as(member, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]),
    );
    const [{ id: theirs }] = await db.as(other, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]),
    );
    const [{ id: shelf }] = await db.as(member, (q) =>
      q<{ id: string }>("insert into public.collections (name) values ('Mine') returning id"),
    );
    await db.as(member, (q) => q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [shelf, mine]));
    await expect(
      db.as(member, (q) => q("update public.collection_books set user_book_id = $1 where collection_id = $2", [theirs, shelf])),
    ).rejects.toThrow();
    // Reordering still works.
    await db.as(member, (q) => q("update public.collection_books set position = 3 where collection_id = $1", [shelf]));
  });
});

describe("club quests (F33)", () => {
  it("leave out members who hide their reading from the club, or are in a block there", async () => {
    const members = async () =>
      (await db.admin<{ id: string }>("select app.quest_members($1) as id", [clubId])).map((r) => r.id).sort();
    expect(await members()).toEqual([owner, admin, member, other].sort());
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'friends')", [owner]);
    await db.as(member, (q) => q("insert into public.blocks (blocked_id) values ($1)", [other]));
    expect(await members()).toEqual([admin]);
    await db.admin("delete from public.blocks where blocker_id = $1", [member]);
    await db.admin("delete from public.user_settings where user_id = $1", [owner]);
  });
});

describe("photo_finish (F39)", () => {
  it("only counts a finish by someone whose reading you can see", async () => {
    const finish = async (user: string) => {
      const [{ id }] = await db.as(user, (q) =>
        q<{ id: string }>(
          "insert into public.user_books (book_id, status) values ($1, 'reading') on conflict (user_id, book_id) do update set status = 'reading' returning id",
          [bookId],
        ),
      );
      await db.as(user, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 100)", [id]));
    };
    await finish(member);
    await finish(other);
    const photoFinish = async () =>
      Number((await db.admin<{ v: number }>("select (app.competition_achievement_values($1) ->> 'photo_finish')::int as v", [member]))[0].v);
    expect(await photoFinish()).toBe(1);
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [other]);
    expect(await photoFinish()).toBe(0);
    await db.admin("delete from public.user_settings where user_id = $1", [other]);
  });
});

describe("book_added_by_me (F14)", () => {
  it("says whether you added a book, without showing who did", async () => {
    const [{ id }] = await db.as(member, (q) => q<{ id: string }>("select public.upsert_book('Mine Alone', '{Me}') as id"));
    const ask = (user: string) =>
      db.as(user, async (q) => (await q<{ mine: boolean }>("select public.book_added_by_me($1) as mine", [id]))[0].mine);
    expect(await ask(member)).toBe(true);
    expect(await ask(other)).toBe(false);
    await expect(db.as(null, (q) => q("select public.book_added_by_me($1)", [id]))).rejects.toThrow();
  });
});

describe("take_rate_limit (F26, F36)", () => {
  it("allows 20 comic lookups a minute per reader", async () => {
    const take = (user: string) =>
      db.as(user, async (q) => (await q<{ ok: boolean }>("select public.take_rate_limit('comics') as ok"))[0].ok);
    // The limit counts per clock minute. Started in a minute's last seconds, the 21st call
    // landed in a fresh minute and was allowed, which failed this test now and then. So the
    // calls only start with most of a minute still ahead of them.
    const [{ left }] = await db.admin<{ left: number }>(
      "select (60 - extract(second from now()))::float8 as left",
    );
    if (left < 10) await new Promise((resolve) => setTimeout(resolve, (left + 1) * 1000));
    for (let i = 0; i < 20; i++) expect(await take(member)).toBe(true);
    expect(await take(member)).toBe(false);
    expect(await take(other)).toBe(true);
    await expect(db.as(member, (q) => q("select public.take_rate_limit('nope')"))).rejects.toThrow();
    await expect(db.as(member, (q) => q("select * from app.rate_counters"))).rejects.toThrow();
  }, 30_000);

  it("stops a reader at the daily cap", async () => {
    await db.admin(
      "insert into app.rate_counters (user_id, bucket, window_start, hits) values ($1, 'book_search:day', date_trunc('day', now()), 1000)",
      [other],
    );
    expect(await db.as(other, async (q) => (await q<{ ok: boolean }>("select public.take_rate_limit('book_search') as ok"))[0].ok)).toBe(false);
  });
});

describe("cover uploads (F23)", () => {
  it("only take the <you>/<book on your shelf>-<time>.jpg shape", async () => {
    const ok = async (name: string) =>
      (await db.as(member, (q) => q<{ ok: boolean }>("select app.is_cover_upload_name($1, $2) as ok", [name, member])))[0].ok;
    expect(await ok(`${member}/${bookId}-1734300000000.jpg`)).toBe(true);
    expect(await ok(`${member}/${bookId}-1734300000000.png`)).toBe(false);
    expect(await ok(`${member}/anything.jpg`)).toBe(false);
    expect(await ok(`${other}/${bookId}-1734300000000.jpg`)).toBe(false);
    // A book that isn't on your shelf.
    const [{ id: elsewhere }] = await db.admin<{ id: string }>("insert into public.books (title) values ('Not mine') returning id");
    expect(await ok(`${member}/${elsewhere}-1734300000000.jpg`)).toBe(false);
  });
});
