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
