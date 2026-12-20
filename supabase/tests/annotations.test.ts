import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type Query, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let book: string;
let otherEdition: string;
let otherBook: string;

const FILE = "urn:uuid:piranesi-epub";

interface Mark {
  id: string;
  kind: string;
  excerpt: string;
  note: string | null;
  color: string | null;
  deleted_at: string | null;
  updated_at: string;
  synced_at: string;
  book_id: string | null;
}

const uuid = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

/** What the phone sends: insert, or update when the id is already there. */
function push(q: Query, mark: Record<string, unknown>) {
  const row = { book_key: FILE, kind: "highlight", chapter_index: 0, char_offset: 0, length: 5, excerpt: "", ...mark };
  const columns = Object.keys(row);
  const updates = columns.filter((c) => c !== "id").map((c) => `${c} = excluded.${c}`).join(", ");
  return q(
    `insert into public.annotations (${columns.join(", ")}) values (${columns.map((_, i) => `$${i + 1}`).join(", ")})
     on conflict (id) do update set ${updates}`,
    Object.values(row),
  );
}

const one = async (viewer: string | null, id: string) =>
  (await db.as(viewer, (q) => q<Mark>("select * from public.annotations where id = $1", [id])))[0];

const since = (viewer: string, cursor: string | null = null, after: string | null = null, limit = 500) =>
  db.as(viewer, async (q) => (await q<{ rows: Mark[] }>("select public.annotations_since($1, $2, $3) as rows", [cursor, after, limit]))[0].rows);

const marks = (viewer: string, id = book) =>
  db.as(viewer, async (q) => (await q<{ rows: { id: string; excerpt: string; note: string | null }[] }>("select public.my_book_marks($1) as rows", [id]))[0].rows);

async function expectRefused(action: Promise<unknown>) {
  await expect(action).rejects.toThrow();
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("marks-reader@example.com");
  friend = await db.createUser("marks-friend@example.com");
  const add = async (title: string) =>
    (await db.admin<{ id: string }>("insert into public.books (title, authors) values ($1, '{Susanna Clarke}') returning id", [title]))[0].id;
  book = await add("Piranesi");
  otherEdition = await add("Piranesi");
  otherBook = await add("Jonathan Strange & Mr Norrell");
  // Friends, so anything a friend could see is on the table.
  await db.as(reader, (q) => q("insert into public.friendships (addressee_id) values ($1)", [friend]));
  await db.as(friend, (q) => q("update public.friendships set status = 'accepted' where addressee_id = $1", [friend]));
});

afterAll(async () => {
  await db?.close();
});

describe("reader marks on the account", () => {
  it("keep the id the phone made, and are the reader's alone", async () => {
    await db.as(reader, (q) =>
      push(q, { id: uuid(1), excerpt: "The Beauty of the House is immeasurable", color: "yellow", chapter_index: 1, char_offset: 40, book_id: book, updated_at: "2026-12-01T10:00:00Z", created_at: "2026-12-01T10:00:00Z" }),
    );
    const mine = await one(reader, uuid(1));
    expect(mine.excerpt).toBe("The Beauty of the House is immeasurable");
    expect(await one(friend, uuid(1))).toBeUndefined();
    expect(await db.as(null, (q) => q("select id from public.annotations").catch(() => []))).toEqual([]);
  });

  it("can't be written under someone else's name, or over someone else's mark", async () => {
    await expectRefused(db.as(friend, (q) => push(q, { id: uuid(90), user_id: reader })));
    await expectRefused(db.as(friend, (q) => push(q, { id: uuid(1), excerpt: "mine now", updated_at: "2027-01-01T00:00:00Z" })));
    await db.as(friend, (q) => q("update public.annotations set note = 'sneaky' where id = $1", [uuid(1)]));
    expect((await one(reader, uuid(1))).note).toBeNull();
  });

  it("take the latest change, whichever order devices sync in", async () => {
    const before = await one(reader, uuid(1));
    // A change made later on another device arrives first...
    await db.as(reader, (q) => push(q, { id: uuid(1), excerpt: "The Beauty of the House is immeasurable", color: "pink", chapter_index: 1, char_offset: 40, book_id: book, updated_at: "2026-12-03T10:00:00Z" }));
    // ...then an older one from a phone that was offline.
    await db.as(reader, (q) => push(q, { id: uuid(1), excerpt: "The Beauty of the House is immeasurable", color: "green", chapter_index: 1, char_offset: 40, book_id: book, updated_at: "2026-12-02T10:00:00Z" }));
    const after = await one(reader, uuid(1));
    expect(after.color).toBe("pink");
    expect(new Date(after.updated_at).toISOString()).toBe("2026-12-03T10:00:00.000Z");
    expect(new Date(after.synced_at).getTime()).toBeGreaterThan(new Date(before.synced_at).getTime());
  });

  it("can't move to another book file or become another kind of mark", async () => {
    await expectRefused(db.as(reader, (q) => q("update public.annotations set kind = 'bookmark' where id = $1", [uuid(1)])));
    await expectRefused(db.as(reader, (q) => q("update public.annotations set book_key = 'other' where id = $1", [uuid(1)])));
  });

  it("don't let a clock that runs ahead pin a mark", async () => {
    await db.as(reader, (q) => push(q, { id: uuid(2), kind: "bookmark", chapter_index: 3, updated_at: "2099-01-01T00:00:00Z" }));
    expect(new Date((await one(reader, uuid(2))).updated_at).getFullYear()).toBeLessThan(2099);
  });

  it("are removed by emptying them, so other devices hear of it", async () => {
    await db.as(reader, (q) => push(q, { id: uuid(3), kind: "word", excerpt: "vestibule", context: "I went to the First Vestibule.", chapter_index: 2, book_title: "Piranesi", updated_at: "2026-12-04T10:00:00Z" }));
    await db.as(reader, (q) => q("update public.annotations set deleted_at = $2, updated_at = $2 where id = any($1)", [[uuid(3)], "2026-12-05T10:00:00Z"]));
    const gone = await db.as(reader, (q) => q<Mark & { context: string | null; book_title: string | null }>("select * from public.annotations where id = $1", [uuid(3)]));
    expect(gone[0]).toMatchObject({ excerpt: "", context: null, book_title: null });
    expect(gone[0].deleted_at).not.toBeNull();
    // A stale copy from another device doesn't bring it back; a newer save does.
    await db.as(reader, (q) => push(q, { id: uuid(3), kind: "word", excerpt: "vestibule", chapter_index: 2, updated_at: "2026-12-04T12:00:00Z", deleted_at: null }));
    expect((await one(reader, uuid(3))).deleted_at).not.toBeNull();
    await expectRefused(db.as(reader, (q) => q("delete from public.annotations where id = $1", [uuid(3)])));
  });

  it("refuse text past the limits", async () => {
    await expectRefused(db.as(reader, (q) => push(q, { id: uuid(91), excerpt: "x".repeat(2001) })));
    await expectRefused(db.as(reader, (q) => push(q, { id: uuid(92), note: "x".repeat(2001) })));
    await expectRefused(db.as(reader, (q) => push(q, { id: uuid(93), kind: "doodle" })));
    await expectRefused(db.as(reader, (q) => push(q, { id: uuid(94), color: "#ff0000" })));
  });
});

describe("what a device is missing", () => {
  it("comes oldest first with removed marks included, and only the reader's own", async () => {
    await db.as(friend, (q) => push(q, { id: uuid(50), excerpt: "the friend's own" }));
    const all = await since(reader);
    expect(all.map((r) => r.id).sort()).toEqual([uuid(1), uuid(2), uuid(3)]);
    expect(all.find((r) => r.id === uuid(3))?.deleted_at).not.toBeNull();
    expect(all.every((r) => !("user_id" in r))).toBe(true);
    const stamps = all.map((r) => r.synced_at);
    expect([...stamps].sort()).toEqual(stamps);
  });

  it("pages by the last row seen without skipping or repeating", async () => {
    const first = await since(reader, null, null, 2);
    expect(first).toHaveLength(2);
    const last = first[first.length - 1];
    const rest = await since(reader, last.synced_at, last.id, 2);
    const all = await since(reader);
    expect([...first, ...rest].map((r) => r.id)).toEqual(all.map((r) => r.id));
  });

  it("is only what changed since the last ask", async () => {
    const all = await since(reader);
    const cursor = all[all.length - 1].synced_at;
    await db.admin("select pg_sleep(0.01)");
    await db.as(reader, (q) => q("update public.annotations set note = 'The House', updated_at = now() where id = $1", [uuid(1)]));
    // Rows from the half minute before the cursor come again; that is harmless.
    const changed = await since(reader, cursor);
    expect(changed.map((r) => r.id)).toContain(uuid(1));
    expect(changed.find((r) => r.id === uuid(1))?.note).toBe("The House");
    const later = new Date(Date.now() + 60_000).toISOString();
    expect(await since(reader, later)).toEqual([]);
  });
});

describe("your highlights on a book page", () => {
  it("lists highlights in book order, with notes, from any edition linked to the book", async () => {
    await db.as(reader, (q) => push(q, { id: uuid(4), excerpt: "I am the Beloved Child of the House", chapter_index: 0, char_offset: 12, book_id: otherEdition, updated_at: "2026-12-06T10:00:00Z" }));
    await db.as(reader, (q) => push(q, { id: uuid(5), book_key: "urn:uuid:strange", excerpt: "Can a magician kill a man by magic?", book_id: otherBook, updated_at: "2026-12-06T10:00:00Z" }));
    const rows = await marks(reader);
    expect(rows.map((r) => r.id)).toEqual([uuid(4), uuid(1)]);
    expect(rows[1].note).toBe("The House");
    expect((await marks(reader, otherEdition)).map((r) => r.id)).toEqual([uuid(4), uuid(1)]);
    expect((await marks(reader, otherBook)).map((r) => r.id)).toEqual([uuid(5)]);
  });

  it("leaves out bookmarks, saved words, removed highlights and files that aren't linked", async () => {
    await db.as(reader, (q) => push(q, { id: uuid(6), excerpt: "not linked to a book" }));
    await db.as(reader, (q) => push(q, { id: uuid(7), kind: "bookmark", book_id: book }));
    await db.as(reader, (q) => q("update public.annotations set deleted_at = now(), updated_at = now() where id = $1", [uuid(4)]));
    expect((await marks(reader)).map((r) => r.id)).toEqual([uuid(1)]);
  });

  it("follows a file when it is linked to a book later", async () => {
    await db.as(reader, (q) => q("update public.annotations set book_id = $1 where book_key = $2", [book, FILE]));
    expect((await marks(reader)).map((r) => r.id)).toEqual([uuid(6), uuid(1)]);
    // The link is news for other devices too.
    const fresh = await since(reader, new Date(Date.now() - 1000).toISOString());
    expect(fresh.map((r) => r.id)).toContain(uuid(6));
  });

  it("shows nobody else's, friend or not", async () => {
    expect(await marks(friend)).toEqual([]);
  });

  it("keeps the highlights when the catalog book goes", async () => {
    await db.admin("delete from public.books where id = $1", [otherBook]);
    const kept = await one(reader, uuid(5));
    expect(kept.book_id).toBeNull();
    expect(kept.excerpt).toBe("Can a magician kill a man by magic?");
  });
});

describe("limits", () => {
  it("a book file holds 5,000 marks; removed ones make room", async () => {
    const key = "urn:uuid:big";
    const fill = (from: number, to: number) =>
      db.as(friend, (q) =>
        q(
          `insert into public.annotations (id, book_key, kind, chapter_index, char_offset)
           select gen_random_uuid(), $1, 'bookmark', 0, n from generate_series($2::int, $3::int) n`,
          [key, from, to],
        ),
      );
    await fill(1, 5000);
    await expectRefused(fill(5001, 5001));
    // Saving one that is already there again is not a new mark.
    const [existing] = await db.as(friend, (q) => q<{ id: string }>("select id from public.annotations where book_key = $1 limit 1", [key]));
    await db.as(friend, (q) => push(q, { id: existing.id, book_key: key, kind: "bookmark", updated_at: new Date().toISOString() }));
    await db.as(friend, (q) => q("update public.annotations set deleted_at = now(), updated_at = now() where id = $1", [existing.id]));
    await fill(5001, 5001);
  });

  it("go with the account", async () => {
    await db.admin("delete from auth.users where id = $1", [friend]);
    expect(await db.admin("select 1 from public.annotations where book_key = 'urn:uuid:big' limit 1")).toEqual([]);
  });
});
