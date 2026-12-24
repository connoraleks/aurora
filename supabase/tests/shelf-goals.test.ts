import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
const books: string[] = [];
let friendsBook: string;

const save = (user: string, shelf: string | null, name: string | null, picked: string[] | null, by: string | null = null) =>
  db.as(user, async (q) => {
    const [{ id }] = await q<{ id: string }>("select public.save_shelf_goal($1::uuid, $2, $3::uuid[], $4::date) as id", [shelf, name, picked, by]);
    return id;
  });
const goals = (viewer: string) =>
  db.as(viewer, (q) => q<{ collection_id: string; finish_by: string | null }>("select collection_id, finish_by::text from public.shelf_goals"));
const onShelf = async (shelf: string) =>
  (await db.admin<{ id: string }>("select user_book_id as id from public.collection_books where collection_id = $1", [shelf])).map((r) => r.id).sort();

async function addBook(user: string, title: string) {
  return db.as(user, async (q) => {
    const [{ id }] = await q<{ id: string }>("select public.upsert_book($1) as id", [title]);
    const [row] = await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'want_to_read') returning id", [id]);
    return row.id;
  });
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("shelf-goal-reader@example.com");
  friend = await db.createUser("shelf-goal-friend@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
  for (const title of ["Small Hours", "The Orchard Year", "Tidewrack"]) books.push(await addBook(reader, title));
  friendsBook = await addBook(friend, "Not Yours");
});
afterAll(() => db.close());

describe("read certain books", () => {
  let shelf: string;

  it("makes a shelf with the picked books and a goal on it", async () => {
    shelf = await save(reader, null, "  Winter reading ", [books[0], books[1]], "2027-03-20");
    expect(await goals(reader)).toEqual([{ collection_id: shelf, finish_by: "2027-03-20" }]);
    expect(await onShelf(shelf)).toEqual([books[0], books[1]].sort());
    const [{ name }] = await db.admin<{ name: string }>("select name from public.collections where id = $1", [shelf]);
    expect(name).toBe("Winter reading");
  });

  it("changes the books and the day, and leaves the books alone when none are sent", async () => {
    await save(reader, shelf, null, [books[1], books[2]], null);
    expect(await onShelf(shelf)).toEqual([books[1], books[2]].sort());
    expect((await goals(reader))[0].finish_by).toBeNull();
    await save(reader, shelf, null, null, "2027-04-01");
    expect(await onShelf(shelf)).toEqual([books[1], books[2]].sort());
    expect((await goals(reader))[0].finish_by).toBe("2027-04-01");
  });

  it("needs a book, and makes nothing when it fails", async () => {
    await expect(save(reader, null, "Empty", [])).rejects.toThrow(/at least one book/);
    await expect(save(reader, shelf, null, [])).rejects.toThrow(/at least one book/);
    await expect(save(reader, null, "Borrowed", [friendsBook])).rejects.toThrow(/row-level security/);
    await expect(save(reader, null, "winter READING", [books[0]])).rejects.toThrow(/collections_user_name/);
    const names = await db.admin<{ name: string }>("select name from public.collections where user_id = $1", [reader]);
    expect(names.map((n) => n.name)).toEqual(["Winter reading"]);
  });

  it("is the reader's alone: friends see the shelf, not the goal, and can't set one on it", async () => {
    expect(await db.as(friend, (q) => q("select id from public.collections where id = $1", [shelf]))).toHaveLength(1);
    expect(await goals(friend)).toEqual([]);
    await expect(save(friend, shelf, null, null)).rejects.toThrow();
    await expect(db.as(friend, (q) => q("insert into public.shelf_goals (collection_id) values ($1)", [shelf]))).rejects.toThrow();
  });

  it("keeps the shelf when the goal goes, and goes with the shelf", async () => {
    await db.as(reader, (q) => q("delete from public.shelf_goals where collection_id = $1", [shelf]));
    expect(await goals(reader)).toEqual([]);
    expect(await onShelf(shelf)).toHaveLength(2);
    await save(reader, shelf, null, null);
    await db.as(reader, (q) => q("delete from public.collections where id = $1", [shelf]));
    expect(await goals(reader)).toEqual([]);
  });
});
