import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// System audit 2026-12-18: what a sender learns from the notes they sent must not tell them
// about a shelf they can't see.

let db: TestDb;
let ana: string; // sends the notes
let ben: string; // Ana's friend, shelf "Only me"
let cy: string; // Ana's friend, shelf shared with friends
let book: string;
let other: string;

interface Sent {
  id: string;
  kind: string;
  percent: number | null;
  reached_at: string | null;
  outcome: string | null;
  recipient: { id: string };
  book: { id: string };
}

const send = (to: string, kind: "recommend" | "spot", bookId: string, percent: number | null = null) =>
  db.as(ana, (q) =>
    q("insert into public.friend_notes (recipient_id, book_id, kind, percent, body) values ($1, $2, $3, $4, $5)", [
      to,
      bookId,
      kind,
      percent,
      kind === "spot" ? "Wait for it" : null,
    ]),
  );

const sent = async (bookId: string | null = null) =>
  (await db.as(ana, (q) => q<{ notes: Sent[] }>("select public.sent_friend_notes($1) as notes", [bookId])))[0].notes;

const rowsAnaReads = (to: string) =>
  db.as(ana, (q) => q<{ id: string }>("select id from public.friend_notes where recipient_id = $1", [to]));

const setProgress = (user: string, bookId: string, percent: number) =>
  db.as(user, (q) =>
    q(
      `insert into public.user_books (book_id, status, progress_percent) values ($1, 'reading', $2)
       on conflict (user_id, book_id) do update set progress_percent = excluded.progress_percent`,
      [bookId, percent],
    ),
  );

const kinds = async (user: string) =>
  (await db.admin<{ kind: string }>("select kind from public.notifications where user_id = $1 order by kind", [user])).map((r) => r.kind);

beforeAll(async () => {
  db = await createTestDb();
  ana = await db.createUser("np-ana@example.com");
  ben = await db.createUser("np-ben@example.com");
  cy = await db.createUser("np-cy@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted')", [ana, ben, cy]);
  [book, other] = (await db.admin<{ id: string }>("insert into public.books (title) values ('Piranesi'), ('Dune') returning id")).map((r) => r.id);
  await db.as(ben, (q) =>
    q("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [ben]),
  );
  await setProgress(ben, book, 42);
  await setProgress(cy, book, 42);
});

afterAll(async () => {
  await db?.close();
});

describe("notes sent to a friend whose shelf is Only me", () => {
  it("say nothing about the shelf or the place in the book", async () => {
    await send(ben, "recommend", book); // on Ben's shelf
    await send(ben, "recommend", other); // not on it
    for (const percent of [25, 40, 42, 43, 50]) await send(ben, "spot", book, percent);

    // The rows themselves are not Ana's to read, whatever Ben did with them.
    expect(await rowsAnaReads(ben)).toEqual([]);

    const notes = (await sent()).filter((n) => n.recipient.id === ben);
    expect(notes).toHaveLength(7);
    expect(notes.every((n) => n.reached_at === null && n.outcome === null)).toBe(true);
  });

  it("still say nothing as the friend reads on and adds the book", async () => {
    await setProgress(ben, book, 60);
    await setProgress(ben, other, 5);
    expect(await rowsAnaReads(ben)).toEqual([]);
    const notes = (await sent()).filter((n) => n.recipient.id === ben);
    expect(notes.every((n) => n.reached_at === null && n.outcome === null)).toBe(true);
    // Ana isn't told the recommended book landed in a library she can't see.
    expect(await kinds(ana)).not.toContain("recommendation_added");
  });

  it("work as before for the friend who received them", async () => {
    const mine = await db.as(ben, (q) =>
      q<{ kind: string; percent: string | null; reached: boolean; outcome: string | null }>(
        "select kind, percent, reached_at is not null as reached, outcome from public.friend_notes where recipient_id = $1 order by kind, percent",
        [ben],
      ),
    );
    // Both recommendations (now in the library) and every note up to 60%.
    expect(mine.filter((n) => n.kind === "recommend").map((n) => n.outcome)).toEqual(["added", "added"]);
    expect(mine.filter((n) => n.kind === "spot").map((n) => [Number(n.percent), n.reached])).toEqual([
      [25, true],
      [40, true],
      [42, true],
      [43, true],
      [50, true],
    ]);
    expect(await kinds(ben)).toContain("spot_note_reached");
  });

  it("can still be taken back by the sender", async () => {
    const [first] = (await sent(other)).filter((n) => n.recipient.id === ben);
    const gone = await db.as(ana, (q) => q<{ ok: boolean }>("select public.delete_friend_note($1) as ok", [first.id]));
    expect(gone[0].ok).toBe(true);
    expect((await sent(other)).filter((n) => n.recipient.id === ben)).toEqual([]);
  });

  it("can't be removed by someone else", async () => {
    const [note] = (await sent(book)).filter((n) => n.recipient.id === ben);
    const gone = await db.as(cy, (q) => q<{ ok: boolean }>("select public.delete_friend_note($1) as ok", [note.id]));
    expect(gone[0].ok).toBe(false);
    expect((await sent(book)).some((n) => n.id === note.id)).toBe(true);
  });
});

describe("notes sent to a friend whose reading the sender may see", () => {
  it("still show what happened to them", async () => {
    await send(cy, "recommend", book); // already on Cy's shelf
    await send(cy, "recommend", other);
    await send(cy, "spot", book, 30); // Cy is at 42%
    await send(cy, "spot", book, 80);

    expect(await rowsAnaReads(cy)).toHaveLength(4);
    let notes = (await sent()).filter((n) => n.recipient.id === cy);
    const status = (kind: string, bookId: string, percent: number | null = null) =>
      notes.find((n) => n.kind === kind && n.book.id === bookId && (percent === null || Number(n.percent) === percent));
    expect(status("recommend", book)?.outcome).toBe("added");
    expect(status("recommend", other)?.outcome).toBeNull();
    expect(status("spot", book, 30)?.reached_at).not.toBeNull();
    expect(status("spot", book, 80)?.reached_at).toBeNull();

    await setProgress(cy, other, 1);
    await setProgress(cy, book, 90);
    notes = (await sent()).filter((n) => n.recipient.id === cy);
    expect(status("recommend", other)?.outcome).toBe("added");
    expect(status("spot", book, 80)?.reached_at).not.toBeNull();
    expect(await kinds(ana)).toContain("recommendation_added");
  });

  it("never pass on that a recommendation was put away", async () => {
    const third = (await db.admin<{ id: string }>("insert into public.books (title) values ('Emma') returning id"))[0].id;
    await send(cy, "recommend", third);
    const [note] = await sent(third);
    await db.as(cy, (q) => q("select public.dismiss_recommendation($1)", [note.id]));
    expect((await sent(third))[0].outcome).toBeNull();
  });

  it("hide the marks once that friend's shelf becomes Only me", async () => {
    await db.as(cy, (q) =>
      q("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me') on conflict (user_id) do update set shelf_visibility = 'only_me'", [cy]),
    );
    expect(await rowsAnaReads(cy)).toEqual([]);
    const notes = (await sent()).filter((n) => n.recipient.id === cy);
    expect(notes.length).toBeGreaterThan(0);
    expect(notes.every((n) => n.reached_at === null && n.outcome === null)).toBe(true);
  });
});

describe("the comic 'collects' line", () => {
  it("is the server's to write, not a reader's", async () => {
    const trade = (
      await db.admin<{ id: string }>("insert into public.books (title, metron_id, comic_kind) values ('Saga Vol. 1', '9001', 'collected') returning id")
    )[0].id;
    await expect(
      db.as(ana, (q) => q("select public.set_comic_collects($1, $2, $3)", [trade, ["1", "2"], "Anything a reader types"])),
    ).rejects.toThrow(/permission denied/);
    const saved = await db.asServer((q) => q<{ ok: boolean }>("select public.set_comic_collects($1, $2, $3) as ok", [trade, ["1", "2"], "Saga #1-2"]));
    expect(saved[0].ok).toBe(true);
    const row = await db.admin<{ collects_label: string }>("select collects_label from public.books where id = $1", [trade]);
    expect(row[0].collects_label).toBe("Saga #1-2");
  });
});
