import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let friend: string;
let blocked: string;

const save = (as: string, plate: unknown, of: string = as) =>
  db.as(as, (q) => q<{ id: string }>("update public.profiles set bookplate = $1::jsonb where id = $2 returning id", [plate === null ? null : JSON.stringify(plate), of]));

const read = async (as: string, of: string) =>
  (await db.as(as, (q) => q<{ bookplate: unknown }>("select bookplate from public.profiles where id = $1", [of])))[0]?.bookplate;

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("bookplate-owner@example.com");
  friend = await db.createUser("bookplate-friend@example.com");
  blocked = await db.createUser("bookplate-blocked@example.com");
  await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [owner, blocked]);
});

afterAll(async () => {
  await db?.close();
});

describe("bookplates", () => {
  it("starts with none", async () => {
    expect(await read(owner, owner)).toBeNull();
  });

  it("saves a drawing with initials, a drawing alone, or initials alone", async () => {
    for (const plate of [
      { frame: "seal", ink: "forest", motif: "worm", initials: "CA" },
      { frame: "round", ink: "oxblood", motif: "cat" },
      { frame: "plate", ink: "navy", initials: "R2" },
    ]) {
      expect(await save(owner, plate)).toHaveLength(1);
      expect(await read(owner, owner)).toEqual(plate);
    }
  });

  it("is read wherever the profile is, and not across a block", async () => {
    await save(owner, { frame: "seal", ink: "plum", motif: "moon", initials: "CA" });
    expect(await read(friend, owner)).toEqual({ frame: "seal", ink: "plum", motif: "moon", initials: "CA" });
    expect(await read(blocked, owner)).toBeUndefined();
  });

  it("is only its owner's to change", async () => {
    expect(await save(friend, { frame: "round", ink: "rust", motif: "ghost" }, owner)).toHaveLength(0);
    expect(await read(owner, owner)).toEqual({ frame: "seal", ink: "plum", motif: "moon", initials: "CA" });
  });

  it("refuses what the apps can't draw", async () => {
    const good = { frame: "round", ink: "oxblood", motif: "book", initials: "CA" };
    for (const bad of [
      { ...good, frame: "hexagon" },
      { ...good, ink: "#ff0000" },
      { ...good, motif: "dragon" },
      { ...good, motif: null },
      { ...good, initials: "ca" },
      { ...good, initials: "CAAA" },
      { ...good, initials: "" },
      { ...good, initials: "É" },
      { ...good, initials: "C A" },
      { ...good, initials: "KKK" },
      { ...good, initials: 7 },
      { ...good, note: "extra" },
      { frame: "round", ink: "oxblood" }, // nothing to print
      { ink: "oxblood", motif: "book" },
      { frame: "round", motif: "book" },
      ["round", "oxblood", "book"],
      "round",
    ]) {
      await expect(save(owner, bad), JSON.stringify(bad)).rejects.toThrow(/profiles_bookplate/);
    }
  });

  it("can be taken off again", async () => {
    expect(await save(owner, null)).toHaveLength(1);
    expect(await read(owner, owner)).toBeNull();
  });
});
