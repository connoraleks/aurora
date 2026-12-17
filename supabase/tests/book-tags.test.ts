import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let copy: string;
let friendCopy: string;

const tags = (viewer: string, id = copy) =>
  db.as(viewer, async (q) => (await q<{ tag: string }>("select tag from public.book_tags where user_book_id = $1 order by created_at, tag", [id])).map((r) => r.tag));
const add = (user: string, tag: string, id = copy) => db.as(user, (q) => q("insert into public.book_tags (user_book_id, tag) values ($1, $2)", [id, tag]));

async function expectRefused(action: Promise<unknown>) {
  await expect(action).rejects.toThrow();
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("tags-reader@example.com");
  friend = await db.createUser("tags-friend@example.com");
  const [book] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Piranesi', '{Susanna Clarke}') returning id");
  const own = (user: string) =>
    db.as(user, async (q) => (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'finished') returning id", [book.id]))[0].id);
  copy = await own(reader);
  friendCopy = await own(friend);
  // Friends, so the friend can see the reader's library.
  await db.as(reader, (q) => q("insert into public.friendships (addressee_id) values ($1)", [friend]));
  await db.as(friend, (q) => q("update public.friendships set status = 'accepted' where addressee_id = $1", [friend]));
});

afterAll(async () => {
  await db?.close();
});

describe("book tags", () => {
  it("are added to your own copy, tidied", async () => {
    // Runs of spaces and line breaks become one space.
    await add(reader, "  comfort \n  read ");
    await add(reader, "Beach");
    expect(await tags(reader)).toEqual(["comfort read", "Beach"]);
  });

  it("come back together, by copy, in the order they were added", async () => {
    const mine = await db.as(reader, (q) => q<{ tags: Record<string, string[]> }>("select public.my_book_tags() as tags"));
    expect(mine[0].tags).toEqual({ [copy]: ["comfort read", "Beach"] });
    const theirs = await db.as(friend, (q) => q<{ tags: Record<string, string[]> }>("select public.my_book_tags() as tags"));
    expect(theirs[0].tags).toEqual({});
  });

  it("are private: a friend who sees the library sees no tags", async () => {
    const seen = await db.as(friend, (q) => q<{ id: string }>("select id from public.user_books where id = $1", [copy]));
    expect(seen).toHaveLength(1);
    expect(await tags(friend)).toEqual([]);
    expect(await db.as(null, (q) => q("select tag from public.book_tags").catch(() => []))).toEqual([]);
  });

  it("can't be put on someone else's copy, or under someone else's name", async () => {
    await expectRefused(add(friend, "mine now"));
    await expectRefused(db.as(friend, (q) => q("insert into public.book_tags (user_book_id, user_id, tag) values ($1, $2, 'sneaky')", [copy, reader])));
    await expectRefused(db.as(friend, (q) => q("insert into public.book_tags (user_book_id, user_id, tag) values ($1, $2, 'sneaky')", [friendCopy, reader])));
    expect(await tags(reader)).toEqual(["comfort read", "Beach"]);
  });

  it("are one short line, once per copy whatever the capitals", async () => {
    await expectRefused(add(reader, "beach"));
    await expectRefused(add(reader, "   "));
    await expectRefused(add(reader, "x".repeat(25)));
    await expectRefused(add(reader, "one, two"));
    await add(reader, "x".repeat(24));
    expect(await tags(reader)).toHaveLength(3);
  });

  it("stop at 10 a copy", async () => {
    for (let i = 4; i <= 10; i++) await add(reader, `tag ${i}`);
    await expectRefused(add(reader, "one too many"));
    expect(await tags(reader)).toHaveLength(10);
  });

  it("are removed by their owner only, and go when the copy does", async () => {
    await db.as(friend, (q) => q("delete from public.book_tags where user_book_id = $1", [copy]));
    expect(await tags(reader)).toHaveLength(10);
    await db.as(reader, (q) => q("delete from public.book_tags where user_book_id = $1 and tag = 'Beach'", [copy]));
    expect(await tags(reader)).toHaveLength(9);
    await add(friend, "borrowed", friendCopy);
    await db.as(friend, (q) => q("delete from public.user_books where id = $1", [friendCopy]));
    expect(await db.admin("select 1 from public.book_tags where user_book_id = $1", [friendCopy])).toEqual([]);
  });
});
