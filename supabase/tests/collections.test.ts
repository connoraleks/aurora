import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let stranger: string;
let entry: string;
let friendEntry: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("shelves-reader@example.com");
  friend = await db.createUser("shelves-friend@example.com");
  stranger = await db.createUser("shelves-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [
    reader,
    friend,
  ]);
  const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ('Shelved') returning id");
  [{ id: entry }] = await db.as(reader, (q) =>
    q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'finished') returning id", [book.id]),
  );
  [{ id: friendEntry }] = await db.as(friend, (q) =>
    q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [book.id]),
  );
});

afterAll(async () => {
  await db?.close();
});

describe("custom shelves", () => {
  let shelf: string;

  it("lets a reader make a shelf and put their own books on it", async () => {
    [{ id: shelf }] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.collections (name) values ('Favorites') returning id"),
    );
    await db.as(reader, (q) => q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [shelf, entry]));
    const rows = await db.as(reader, (q) => q("select user_book_id from public.collection_books where collection_id = $1", [shelf]));
    expect(rows).toEqual([{ user_book_id: entry }]);
  });

  it("rejects duplicate names, ignoring case and spaces", async () => {
    await expect(db.as(reader, (q) => q("insert into public.collections (name) values ('  favorites ')"))).rejects.toThrow();
  });

  it("won't take someone else's shelf entry", async () => {
    await expect(
      db.as(reader, (q) => q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [shelf, friendEntry])),
    ).rejects.toThrow();
  });

  it("shows shelves to friends but not strangers, and only the owner can change them", async () => {
    expect(await db.as(friend, (q) => q("select name from public.collections where user_id = $1", [reader]))).toHaveLength(1);
    expect(await db.as(friend, (q) => q("select * from public.collection_books where collection_id = $1", [shelf]))).toHaveLength(1);
    expect(await db.as(stranger, (q) => q("select name from public.collections where user_id = $1", [reader]))).toHaveLength(0);
    expect(await db.as(stranger, (q) => q("select * from public.collection_books where collection_id = $1", [shelf]))).toHaveLength(0);
    expect(await db.as(friend, (q) => q("update public.collections set name = 'Mine' where id = $1 returning id", [shelf]))).toHaveLength(0);
    expect(await db.as(friend, (q) => q("delete from public.collection_books where collection_id = $1 returning 1", [shelf]))).toHaveLength(0);
  });

  it("follows the reader's shelf visibility", async () => {
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [reader]);
    expect(await db.as(friend, (q) => q("select name from public.collections where user_id = $1", [reader]))).toHaveLength(0);
    await db.admin("update public.user_settings set shelf_visibility = 'friends_and_clubs' where user_id = $1", [reader]);
  });

  it("drops a book from its shelves when it leaves the shelf", async () => {
    await db.as(reader, (q) => q("delete from public.user_books where id = $1", [entry]));
    expect(await db.admin("select * from public.collection_books where collection_id = $1", [shelf])).toHaveLength(0);
  });
});

describe("custom order", () => {
  it("lets the owner reorder their shelves and the books on a shelf, and nobody else", async () => {
    const [b1] = await db.admin<{ id: string }>("insert into public.books (title) values ('First') returning id");
    const [b2] = await db.admin<{ id: string }>("insert into public.books (title) values ('Second') returning id");
    const [{ id: entry }] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [b1.id]),
    );
    const [{ id: entry2 }] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [b2.id]),
    );
    const [{ id: a }] = await db.as(reader, (q) => q<{ id: string }>("insert into public.collections (name) values ('Order A') returning id"));
    const [{ id: b }] = await db.as(reader, (q) => q<{ id: string }>("insert into public.collections (name) values ('Order B') returning id"));
    await db.as(reader, (q) =>
      q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2), ($1, $3)", [a, entry, entry2]),
    );

    await db.as(reader, (q) => q("select public.reorder_collection_books($1, $2)", [a, [entry2, entry]]));
    const books = await db.as(reader, (q) =>
      q<{ user_book_id: string }>("select user_book_id from public.collection_books where collection_id = $1 order by position", [a]),
    );
    expect(books.map((r) => r.user_book_id)).toEqual([entry2, entry]);

    await db.as(reader, (q) => q("select public.reorder_collections($1)", [[b, a]]));
    const shelves = await db.as(reader, (q) =>
      q<{ id: string }>("select id from public.collections where id = any($1) order by position", [[a, b]]),
    );
    expect(shelves.map((r) => r.id)).toEqual([b, a]);

    // A friend can see the shelf but their reorder changes nothing.
    await db.as(friend, (q) => q("select public.reorder_collection_books($1, $2)", [a, [entry, entry2]]));
    await db.as(friend, (q) => q("select public.reorder_collections($1)", [[a, b]]));
    const after = await db.as(reader, (q) =>
      q<{ user_book_id: string }>("select user_book_id from public.collection_books where collection_id = $1 order by position", [a]),
    );
    expect(after.map((r) => r.user_book_id)).toEqual([entry2, entry]);
    const shelvesAfter = await db.as(reader, (q) =>
      q<{ id: string }>("select id from public.collections where id = any($1) order by position", [[a, b]]),
    );
    expect(shelvesAfter.map((r) => r.id)).toEqual([b, a]);
  });
});

describe("library order", () => {
  it("saves your order within a section without touching updated_at, and resets on a move", async () => {
    const [b1] = await db.admin<{ id: string }>("insert into public.books (title) values ('Lib One') returning id");
    const [b2] = await db.admin<{ id: string }>("insert into public.books (title) values ('Lib Two') returning id");
    const [{ id: one }] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [b1.id]),
    );
    const [{ id: two }] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [b2.id]),
    );
    const stamp = async (id: string) =>
      new Date((await db.admin<{ updated_at: Date }>("select updated_at from public.user_books where id = $1", [id]))[0].updated_at).getTime();
    const before = await stamp(two);

    await db.as(reader, (q) => q("select public.reorder_library($1)", [[two, one]]));
    const rows = await db.admin<{ id: string; library_position: number }>(
      "select id, library_position from public.user_books where id = any($1) order by library_position",
      [[one, two]],
    );
    expect(rows.map((r) => r.id)).toEqual([two, one]);
    expect(rows.map((r) => r.library_position)).toEqual([1, 2]);
    expect(await stamp(two)).toBe(before);

    // Someone else's reorder changes nothing.
    await db.as(friend, (q) => q("select public.reorder_library($1)", [[one, two]]));
    const [{ library_position }] = await db.admin<{ library_position: number }>(
      "select library_position from public.user_books where id = $1",
      [two],
    );
    expect(library_position).toBe(1);

    // Moving to another section starts it unplaced there, and is a real update.
    await db.as(reader, (q) => q("update public.user_books set status = 'want_to_read' where id = $1", [two]));
    const [moved] = await db.admin<{ library_position: number }>("select library_position from public.user_books where id = $1", [two]);
    expect(moved.library_position).toBe(0);
    expect(await stamp(two)).toBeGreaterThan(before);
  });
});

describe("stacks", () => {
  const shelve = async (title: string, status = "want_to_read") => {
    const [b] = await db.admin<{ id: string }>("insert into public.books (title) values ($1) returning id", [title]);
    const [{ id }] = await db.as(reader, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, $2) returning id", [b.id, status]),
    );
    return id;
  };
  const stackOf = async (id: string) =>
    (await db.admin<{ stack_id: string | null }>("select stack_id from public.user_books where id = $1", [id]))[0].stack_id;

  it("stacks your books, takes a book out when it changes section, and dissolves a stack of one", async () => {
    const a = await shelve("Stack A");
    const b = await shelve("Stack B");
    const c = await shelve("Stack C");
    const [{ stack_books: stack }] = await db.as(reader, (q) =>
      q<{ stack_books: string }>("select public.stack_books($1, 'Cozy')", [[a, b]]),
    );
    expect(await stackOf(a)).toBe(stack);
    expect(await stackOf(b)).toBe(stack);

    await db.as(reader, (q) => q("select public.stack_books($1, null, $2)", [[c], stack]));
    expect(await stackOf(c)).toBe(stack);

    // Starting a book takes it out of the stack; two left, still a stack.
    await db.as(reader, (q) => q("update public.user_books set status = 'reading' where id = $1", [c]));
    expect(await stackOf(c)).toBeNull();
    expect(await stackOf(a)).toBe(stack);

    // Taking one more out leaves one: the stack goes, and the last book is freed.
    await db.as(reader, (q) => q("update public.user_books set stack_id = null where id = $1", [a]));
    expect(await stackOf(b)).toBeNull();
    const left = await db.admin("select 1 from public.book_stacks where id = $1", [stack]);
    expect(left).toHaveLength(0);
  });

  it("keeps a Read book in its stack when its year changes, and saves your order inside a stack", async () => {
    const a = await shelve("Years A", "finished");
    const b = await shelve("Years B", "finished");
    const c = await shelve("Years C", "finished");
    await db.as(reader, (q) => q("update public.user_books set finished_on = '2024-05-01' where id = $1", [a]));
    await db.as(reader, (q) => q("update public.user_books set finished_on = '2026-02-01' where id = any($1)", [[b, c]]));
    const [{ stack_books: stack }] = await db.as(reader, (q) =>
      q<{ stack_books: string }>("select public.stack_books($1, 'Saga')", [[a, b, c]]),
    );
    const place = async (id: string) =>
      (await db.admin<{ stack_position: number; library_position: number }>("select stack_position, library_position from public.user_books where id = $1", [id]))[0];

    await db.as(reader, (q) => q("select public.reorder_stack($1, $2)", [stack, [c, a, b]]));
    expect((await place(c)).stack_position).toBe(1);
    expect((await place(a)).stack_position).toBe(2);
    expect((await place(b)).stack_position).toBe(3);

    // Read in another year: it gives up its place in the year's order, not its stack.
    await db.as(reader, (q) => q("select public.reorder_library($1)", [[b, c]]));
    await db.as(reader, (q) => q("update public.user_books set finished_on = '2025-07-01' where id = $1", [b]));
    expect(await stackOf(b)).toBe(stack);
    expect(await place(b)).toEqual({ stack_position: 3, library_position: 0 });

    // Arranging a stack is not an update to its books, and only reaches books in that stack.
    const stamp = async (id: string) =>
      (await db.admin<{ updated_at: Date }>("select updated_at from public.user_books where id = $1", [id]))[0].updated_at.getTime();
    const before = await stamp(a);
    const outside = await shelve("Years Outside", "finished");
    await db.as(reader, (q) => q("select public.reorder_stack($1, $2)", [stack, [outside, a, c, b]]));
    expect(await stamp(a)).toBe(before);
    expect((await place(outside)).stack_position).toBe(0);
    expect((await place(a)).stack_position).toBe(2);

    // A change of status still takes it out, and it keeps no place from the stack.
    await db.as(reader, (q) => q("update public.user_books set status = 'want_to_read' where id = $1", [a]));
    expect(await stackOf(a)).toBeNull();
    expect((await place(a)).stack_position).toBe(0);

    // Someone else can't arrange your stack.
    await db.as(friend, (q) => q("select public.reorder_stack($1, $2)", [stack, [b, c]]));
    expect((await place(c)).stack_position).toBe(3);
  });

  it("shows stacks to people who can see the library and keeps them to their owner", async () => {
    const a = await shelve("Private A");
    const b = await shelve("Private B");
    const [{ stack_books: stack }] = await db.as(reader, (q) =>
      q<{ stack_books: string }>("select public.stack_books($1, 'Mine')", [[a, b]]),
    );
    // A friend sees the stack on the reader's profile (as they see the shelves); a stranger doesn't.
    expect(await db.as(friend, (q) => q("select id from public.book_stacks where id = $1", [stack]))).toHaveLength(1);
    expect(await db.as(stranger, (q) => q("select id from public.book_stacks where id = $1", [stack]))).toHaveLength(0);
    // Looking is all: a friend can't rename or delete it.
    await db.as(friend, (q) => q("update public.book_stacks set name = 'Theirs now' where id = $1", [stack]));
    await db.as(friend, (q) => q("delete from public.book_stacks where id = $1", [stack]));
    expect(await db.admin("select name from public.book_stacks where id = $1", [stack])).toEqual([{ name: "Mine" }]);
    // A friend can't put their own book in it.
    const [fb] = await db.admin<{ id: string }>("insert into public.books (title) values ('Theirs') returning id");
    const [{ id: theirs }] = await db.as(friend, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'want_to_read') returning id", [fb.id]),
    );
    await expect(db.as(friend, (q) => q("update public.user_books set stack_id = $1 where id = $2", [stack, theirs]))).rejects.toThrow();
    await expect(db.as(friend, (q) => q("select public.stack_books($1, null, $2)", [[theirs], stack]))).rejects.toThrow();
  });
});
