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

  it("can be taken back by the sender only", async () => {
    await db.as(ana, (q) => q("delete from public.cheers"));
    expect(await db.as(ben, (q) => q("select * from public.cheers"))).toHaveLength(1);
    await db.as(ben, (q) => q("delete from public.cheers where emoji = 'party'"));
    expect(await db.as(ben, (q) => q("select * from public.cheers"))).toHaveLength(0);
  });
});
