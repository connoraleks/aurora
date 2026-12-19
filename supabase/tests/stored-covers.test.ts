import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("reader@example.com");
  const [book] = await db.admin<{ id: string }>(
    "insert into public.books (title, cover_url) values ('Dune', 'https://covers.openlibrary.org/b/id/111-L.jpg') returning id",
  );
  const [other] = await db.admin<{ id: string }>("insert into public.books (title) values ('Other') returning id");
  await db.admin("insert into public.user_books (user_id, book_id, status) values ($1, $2, 'reading')", [reader, book.id]);
  await db.admin(
    "insert into public.user_books (user_id, book_id, status, cover_url) values ($1, $2, 'reading', 'https://covers.openlibrary.org/b/id/222-L.jpg')",
    [reader, other.id],
  );
});

afterAll(async () => {
  await db?.close();
});

const known = (id: number) =>
  db.asServer(async (q) => (await q<{ ok: boolean }>("select public.is_catalog_cover($1) as ok", [id]))[0].ok);

describe("is_catalog_cover", () => {
  it("knows covers that a book or a reader's own copy uses", async () => {
    expect(await known(111)).toBe(true);
    expect(await known(222)).toBe(true);
    expect(await known(333)).toBe(false);
    // Not a prefix match: 11 isn't 111.
    expect(await known(11)).toBe(false);
  });

  it("is for the server only", async () => {
    await expect(db.as(reader, (q) => q("select public.is_catalog_cover(111)"))).rejects.toThrow(/permission denied/);
    await expect(db.as(null, (q) => q("select public.is_catalog_cover(111)"))).rejects.toThrow(/permission denied/);
  });
});
