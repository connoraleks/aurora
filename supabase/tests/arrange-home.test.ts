import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;

type Row = { home_order: string[]; home_hidden: string[] };
const save = (user: string, order: string[], hidden: string[]) =>
  db.as(user, (q) =>
    q(
      `insert into public.user_settings (user_id, home_order, home_hidden) values ($1, $2, $3)
       on conflict (user_id) do update set home_order = excluded.home_order, home_hidden = excluded.home_hidden`,
      [user, order, hidden],
    ),
  );
const read = (viewer: string, owner: string) =>
  db.as(viewer, (q) => q<Row>("select home_order, home_hidden from public.user_settings where user_id = $1", [owner]));

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("arrange-home-reader@example.com");
  friend = await db.createUser("arrange-home-friend@example.com");
});

afterAll(async () => {
  await db?.close();
});

describe("arrange Home", () => {
  it("starts in the usual order with nothing hidden", async () => {
    await db.as(reader, (q) => q("insert into public.user_settings (user_id) values ($1) on conflict do nothing", [reader]));
    expect(await read(reader, reader)).toEqual([{ home_order: [], home_hidden: [] }]);
  });

  it("keeps the reader's order and hidden cards", async () => {
    await save(reader, ["clubs", "current", "week", "also", "next", "friends", "league"], ["league", "also"]);
    expect(await read(reader, reader)).toEqual([
      { home_order: ["clubs", "current", "week", "also", "next", "friends", "league"], home_hidden: ["league", "also"] },
    ]);
  });

  it("is the reader's own: nobody else reads or changes it", async () => {
    expect(await read(friend, reader)).toEqual([]);
    await db.as(friend, (q) => q("update public.user_settings set home_hidden = '{current}' where user_id = $1", [reader]));
    expect((await read(reader, reader))[0].home_hidden).toEqual(["league", "also"]);
    await expect(save(friend, [], [])).resolves.toBeDefined();
    await expect(
      db.as(friend, (q) => q("insert into public.user_settings (user_id, home_hidden) values ($1, '{week}')", [reader])),
    ).rejects.toThrow();
  });

  it("refuses cards it doesn't know and lists that are too long", async () => {
    await expect(save(reader, ["current", "shop"], [])).rejects.toThrow(/user_settings_home_order/);
    await expect(save(reader, [], ["everything"])).rejects.toThrow(/user_settings_home_hidden/);
    await expect(save(reader, ["week", "week", "week", "week", "week", "week", "week", "week"], [])).rejects.toThrow(/user_settings_home_order/);
  });
});
