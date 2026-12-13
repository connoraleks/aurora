import { readFileSync } from "node:fs";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// Explorer counts each finished book's main genre (books.subjects[1]), not every genre its
// Open Library subjects hint at.
let db: TestDb;
let reader: string;

const explorer = async () => {
  const rows = await db.as(reader, (q) =>
    q<{ key: string; value: string; levels: number[] }>("select * from public.achievement_board($1, 'UTC')", [reader]),
  );
  return rows.find((r) => r.key === "explorer")!;
};

async function finish(title: string, subjects: string[]) {
  const id = await db.as(reader, async (q) => (await q<{ id: string }>("select public.upsert_book($1, '{}', null, null, 2020, 300) as id", [title]))[0].id);
  await db.admin("update public.books set subjects = $2, subjects_checked_at = now() where id = $1", [id, subjects]);
  await db.as(reader, (q) => q("insert into public.user_books (book_id, status, format, finished_on) values ($1, 'finished', 'physical', current_date)", [id]));
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("explorer@example.com");
});

afterAll(async () => {
  await db?.close();
});

describe("Explorer", () => {
  it("counts one genre a book, however many its subjects hint at", async () => {
    await finish("Wizard Politics", ["fantasy", "adventure", "politics", "nature"]);
    await finish("Space Love", ["science-fiction", "romance", "humor", "travel"]);
    await finish("Untagged", []);
    const row = await explorer();
    expect(Number(row.value)).toBe(2);
    await db.as(reader, (q) => q("select * from public.sync_achievements('UTC')"));
    expect((await explorer()).levels).toEqual([]);
  });

  it("doesn't count two books of the same main genre twice", async () => {
    await finish("More Wizards", ["fantasy", "horror"]);
    expect(Number((await explorer()).value)).toBe(2);
  });

  it("earns a level at five main genres", async () => {
    await finish("A Mystery", ["mystery"]);
    await finish("A Memoir", ["memoir", "history"]);
    await finish("Some Poems", ["poetry"]);
    expect(Number((await explorer()).value)).toBe(5);
    await db.as(reader, (q) => q("select * from public.sync_achievements('UTC')"));
    expect((await explorer()).levels).toEqual([1]);
  });

  it("takes back levels the old count gave too early", async () => {
    // The migration's clean-up, run again on someone the old count would have rewarded.
    const cleanup = readFileSync("supabase/migrations/20270107000100_explorer_main_genre.sql", "utf8").split("-- Take back")[1];
    const early = await db.createUser("explorer-early@example.com");
    const id = await db.as(early, async (q) => (await q<{ id: string }>("select public.upsert_book('Everything', '{}', null, null, 2020, 300) as id"))[0].id);
    await db.admin("update public.books set subjects = '{fantasy,adventure,politics,nature}' where id = $1", [id]);
    await db.as(early, (q) => q("insert into public.user_books (book_id, status, format, finished_on) values ($1, 'finished', 'physical', current_date)", [id]));
    await db.admin("insert into public.user_achievements (user_id, key, level) values ($1, 'explorer', 1)", [early]);
    await db.admin(`-- Take back${cleanup}`);
    const left = await db.admin<{ user_id: string }>("select user_id from public.user_achievements where key = 'explorer' and user_id in ($1, $2)", [early, reader]);
    expect(left.map((r) => r.user_id)).toEqual([reader]);
  });
});
