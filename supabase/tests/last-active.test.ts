import { readFileSync } from "node:fs";
import { join } from "node:path";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let sean: string;
let connor: string; // Sean's friend
let stranger: string;
let eventId: string;

beforeAll(async () => {
  db = await createTestDb();
  sean = await db.createUser("la-sean@example.com");
  connor = await db.createUser("la-connor@example.com");
  stranger = await db.createUser("la-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [sean, connor]);
  const bookId = await db.as(connor, async (q) => (await q<{ id: string }>("select public.upsert_book('Carl') as id"))[0].id);
  const [shelf] = await db.as(connor, (q) =>
    q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]),
  );
  const [event] = await db.as(connor, (q) =>
    q<{ id: string }>("insert into public.progress_events (user_book_id, format, percent) values ($1, 'audiobook', 40) returning id", [shelf.id]),
  );
  eventId = event.id;
});

afterAll(async () => {
  await db?.close();
});

const seenBy = (viewer: string, who: string) =>
  db.as(viewer, (q) => q<{ active_at: Date }>("select active_at from public.user_last_active where user_id = $1", [who]));

describe("last active", () => {
  it("is stamped by opening the app (the badge counts) and shown to friends only", async () => {
    expect(await seenBy(connor, sean)).toHaveLength(0);
    await db.as(sean, (q) => q("select public.notification_badges()"));
    expect(await seenBy(connor, sean)).toHaveLength(1);
    expect(await seenBy(sean, sean)).toHaveLength(1);
    expect(await seenBy(stranger, sean)).toHaveLength(0);
  });

  it("is stamped by a cheer", async () => {
    await db.admin("update public.user_last_active set active_at = now() - interval '1 day' where user_id = $1", [sean]);
    await db.as(sean, (q) => q("insert into public.cheers (progress_event_id, emoji) values ($1, 'fire')", [eventId]));
    const [row] = await seenBy(connor, sean);
    expect(Date.now() - new Date(row.active_at).getTime()).toBeLessThan(60_000);
  });

  it("is stamped by a progress log", async () => {
    expect(await seenBy(sean, connor)).toHaveLength(1);
  });

  it("can't be written directly", async () => {
    await expect(
      db.as(sean, (q) => q("update public.user_last_active set active_at = now() + interval '1 day' where user_id = $1", [sean])),
    ).rejects.toThrow();
    await expect(
      db.as(stranger, (q) => q("insert into public.user_last_active (user_id) values ($1)", [stranger])),
    ).rejects.toThrow();
  });

  it("is hidden when Show when I'm reading is off", async () => {
    await db.as(sean, (q) =>
      q("insert into public.user_settings (show_reading_now) values (false) on conflict (user_id) do update set show_reading_now = false"),
    );
    expect(await seenBy(connor, sean)).toHaveLength(0);
    expect(await seenBy(sean, sean)).toHaveLength(1);
  });

  it("is backfilled from what people did before tracking began", async () => {
    // A friend who cheered hours ago, before user_last_active existed, and
    // last logged a day ago: the backfill takes the cheer, not the log.
    const backfill = readFileSync(join(__dirname, "..", "migrations", "20270226000100_last_active_backfill.sql"), "utf8");
    await db.admin("delete from public.user_last_active where user_id in ($1, $2)", [sean, connor]);
    await db.admin("update public.cheers set created_at = now() - interval '10 hours' where from_user = $1", [sean]);
    await db.admin("update public.progress_events set created_at = now() - interval '25 hours' where id = $1", [eventId]);
    await db.admin("delete from public.reading_presence where user_id = $1", [connor]); // the log's green ring
    await db.admin(backfill);
    const [mine] = await seenBy(sean, sean);
    expect(Math.round((Date.now() - new Date(mine.active_at).getTime()) / 3_600_000)).toBe(10);
    const [his] = await seenBy(sean, connor);
    expect(Math.round((Date.now() - new Date(his.active_at).getTime()) / 3_600_000)).toBe(25);
    // Running it again never moves a newer time back.
    await db.as(connor, (q) => q("select public.notification_badges()"));
    await db.admin(backfill);
    const [fresh] = await seenBy(sean, connor);
    expect(Date.now() - new Date(fresh.active_at).getTime()).toBeLessThan(60_000);
  });

  it("does nothing for the website's server", async () => {
    await expect(db.asServer((q) => q("select public.notification_badges()"))).resolves.toBeDefined();
  });
});
