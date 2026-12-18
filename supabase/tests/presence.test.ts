import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let ana: string;
let ben: string; // Ana's friend
let stranger: string;
let bookId: string;
let eventId: string;

beforeAll(async () => {
  db = await createTestDb();
  ana = await db.createUser("rn-ana@example.com");
  ben = await db.createUser("rn-ben@example.com");
  stranger = await db.createUser("rn-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [ana, ben]);
  bookId = await db.as(ana, async (q) => (await q<{ id: string }>("select public.upsert_book('Piranesi') as id"))[0].id);
  const [shelf] = await db.as(ana, (q) =>
    q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]),
  );
  const [event] = await db.as(ana, (q) =>
    q<{ id: string }>("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 100) returning id", [shelf.id]),
  );
  eventId = event.id;
});

afterAll(async () => {
  await db?.close();
});

const presence = (viewer: string) => db.as(viewer, (q) => q<{ user_id: string; book_id: string }>("select * from public.reading_presence"));

describe("reading now", () => {
  it("shows a reader's open book to friends, not strangers", async () => {
    await db.as(ana, (q) => q("select public.set_reading_now($1)", [bookId]));
    expect(await presence(ana)).toHaveLength(1);
    expect((await presence(ben)).map((r) => r.user_id)).toEqual([ana]);
    expect(await presence(stranger)).toHaveLength(0);
  });

  it("can't be written directly", async () => {
    await expect(
      db.as(ben, (q) => q("insert into public.reading_presence (user_id, book_id) values ($1, $2)", [ben, bookId])),
    ).rejects.toThrow();
  });

  it("clears on close and when the setting is turned off", async () => {
    await db.as(ana, (q) => q("select public.set_reading_now(null)"));
    expect(await presence(ben)).toHaveLength(0);

    await db.as(ana, (q) => q("select public.set_reading_now($1)", [bookId]));
    await db.as(ana, (q) =>
      q("insert into public.user_settings (show_reading_now) values (false) on conflict (user_id) do update set show_reading_now = false"),
    );
    expect(await presence(ana)).toHaveLength(0);
    // While it's off, the heartbeat does nothing.
    await db.as(ana, (q) => q("select public.set_reading_now($1)", [bookId]));
    expect(await presence(ben)).toHaveLength(0);
    await db.as(ana, (q) => q("update public.user_settings set show_reading_now = true"));
  });
});

describe("cheers", () => {
  it("lets friends cheer progress, once per emoji", async () => {
    const [row] = await db.as(ben, (q) =>
      q<{ to_user: string }>("insert into public.cheers (progress_event_id, emoji) values ($1, 'party') returning to_user", [eventId]),
    );
    expect(row.to_user).toBe(ana);
    await expect(
      db.as(ben, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'party')", [eventId])),
    ).rejects.toThrow();
    await expect(
      db.as(ben, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'heart')", [eventId])),
    ).rejects.toThrow();
    expect(await db.as(ana, (q) => q("select * from public.cheers where to_user = $1", [ana]))).toHaveLength(1);
  });

  it("refuses strangers, self-cheers and spoofed senders", async () => {
    await expect(
      db.as(stranger, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'clap')", [eventId])),
    ).rejects.toThrow();
    await expect(
      db.as(ana, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'clap')", [eventId])),
    ).rejects.toThrow();
    await expect(
      db.as(ben, (q) => q("insert into public.cheers (progress_event_id, from_user, emoji) values ($1, $2, 'clap')", [eventId, stranger])),
    ).rejects.toThrow();
    expect(await db.as(stranger, (q) => q("select * from public.cheers"))).toHaveLength(0);
  });

  it("can be cleared off Home by the reader who got them", async () => {
    const visible = () =>
      db.as(ana, (q) =>
        q(
          `select c.id from public.cheers c left join public.user_settings s on s.user_id = c.to_user
           where c.to_user = $1 and c.created_at > coalesce(s.cheers_cleared_at, '-infinity')`,
          [ana],
        ),
      );
    const unreadCheers = () => db.as(ana, (q) => q("select id from public.notifications where kind = 'cheer' and read_at is null"));
    expect(await visible()).toHaveLength(1);
    expect(await unreadCheers()).toHaveLength(1);

    await db.as(ana, (q) => q("select public.clear_my_cheers()"));
    expect(await visible()).toHaveLength(0);
    expect(await unreadCheers()).toHaveLength(0);
    await expect(db.as(null, (q) => q("select public.clear_my_cheers()"))).rejects.toThrow();
    // The helper isn't callable from the app, so nobody clears someone else's.
    await expect(db.as(ben, (q) => q("select app.clear_cheers_up_to($1, now())", [ana]))).rejects.toThrow();
  });

  it("clears off Home when the cheer notification is read", async () => {
    await db.admin("update public.user_settings set cheers_cleared_at = null where user_id = $1", [ana]);
    await db.as(ben, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'fire')", [eventId]));
    const [note] = await db.as(ana, (q) =>
      q<{ id: string }>("select id from public.notifications where kind = 'cheer' and read_at is null"),
    );
    await db.as(ana, (q) => q("select public.mark_notifications_read(array[$1]::uuid[])", [note.id]));
    const [row] = await db.admin<{ cleared: boolean }>(
      `select s.cheers_cleared_at >= (select max(created_at) from public.cheers where to_user = $1) as cleared
       from public.user_settings s where s.user_id = $1`,
      [ana],
    );
    expect(row.cleared).toBe(true);
    await db.as(ben, (q) => q("delete from public.cheers where emoji = 'fire'"));
  });

  it("can be taken back by the sender only", async () => {
    await db.as(ana, (q) => q("delete from public.cheers"));
    expect(await db.as(ben, (q) => q("select * from public.cheers"))).toHaveLength(1);
    await db.as(ben, (q) => q("delete from public.cheers where emoji = 'party'"));
    expect(await db.as(ben, (q) => q("select * from public.cheers"))).toHaveLength(0);
  });
});

describe("reading now from progress logs", () => {
  let shelfId: string;
  let carl: string;

  beforeAll(async () => {
    carl = await db.as(ana, async (q) => (await q<{ id: string }>("select public.upsert_book('Dungeon Crawler Carl') as id"))[0].id);
    const [shelf] = await db.as(ana, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [carl]),
    );
    shelfId = shelf.id;
    await db.as(ana, (q) => q("select public.set_reading_now(null)"));
  });

  const log = (percent: number, opts: { source?: string; createdAt?: string } = {}) =>
    db.as(ana, (q) =>
      q<{ id: string }>(
        `insert into public.progress_events (user_book_id, format, percent, source, created_at)
         values ($1, 'audiobook', $2, coalesce($3, 'manual')::public.reading_source, coalesce($4::timestamptz, now())) returning id`,
        [shelfId, percent, opts.source ?? null, opts.createdAt ?? null],
      ),
    );
  const seen = () =>
    db.as(ben, (q) => q<{ user_id: string; book_id: string; via: string }>("select user_id, book_id, via from public.reading_presence"));

  it("lights up when someone logs (widget, Audible share, log sheet)", async () => {
    await log(20);
    expect(await seen()).toEqual([{ user_id: ana, book_id: carl, via: "log" }]);
  });

  it("goes away when that log is taken back", async () => {
    const [row] = await log(25);
    await db.as(ana, (q) => q("delete from public.progress_events where id = $1", [row.id]));
    expect(await seen()).toHaveLength(0);
  });

  it("ignores logs that reach the server late, imports and the reader's own syncs", async () => {
    await log(30, { createdAt: new Date(Date.now() - 60 * 60 * 1000).toISOString() });
    await log(31, { source: "in_app" });
    await log(32, { source: "goodreads" });
    expect(await seen()).toHaveLength(0);
  });

  it("leaves an open reader alone", async () => {
    await db.as(ana, (q) => q("select public.set_reading_now($1)", [bookId]));
    await log(35);
    expect(await seen()).toEqual([{ user_id: ana, book_id: bookId, via: "reader" }]);
    await db.as(ana, (q) => q("select public.set_reading_now(null)"));
  });

  it("ends on a finish", async () => {
    await log(40);
    expect(await seen()).toHaveLength(1);
    await log(100);
    expect(await seen()).toHaveLength(0);
  });

  it("stays off when Show when I'm reading is off", async () => {
    await db.as(ana, (q) => q("update public.user_settings set show_reading_now = false"));
    await db.as(ana, (q) => q("update public.user_books set status = 'reading' where id = $1", [shelfId]));
    await log(50);
    expect(await seen()).toHaveLength(0);
    await db.as(ana, (q) => q("update public.user_settings set show_reading_now = true"));
  });
});
