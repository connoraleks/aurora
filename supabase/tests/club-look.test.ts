import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let admin: string;
let member: string;
let outsider: string;
let clubId: string;
let memberCode: string;

type Look = { emblem: Record<string, string> | null; motto: string | null };
const emblem = { frame: "seal", ink: "forest", motif: "worm", initials: "TR" };
const read = (viewer: string) => db.as(viewer, (q) => q<Look>("select emblem, motto from public.clubs where id = $1", [clubId]));
const save = (user: string, look: Look) =>
  db.as(user, (q) => q<{ id: string }>("update public.clubs set emblem = $2, motto = $3 where id = $1 returning id", [clubId, look.emblem, look.motto]));

async function expectRefused(action: Promise<unknown>) {
  await expect(action).rejects.toThrow();
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("club-look-owner@example.com");
  admin = await db.createUser("club-look-admin@example.com");
  member = await db.createUser("club-look-member@example.com");
  outsider = await db.createUser("club-look-outsider@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Tuesday Readers') as id"))[0].id);
  const [adminCode, code] = await db.as(owner, async (q) => {
    const a = await q<{ code: string }>("insert into public.club_invites (club_id, role) values ($1, 'admin') returning code", [clubId]);
    const m = await q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]);
    return [a[0].code, m[0].code];
  });
  memberCode = code;
  await db.as(admin, (q) => q("select public.redeem_club_invite($1)", [adminCode]));
  await db.as(member, (q) => q("select public.redeem_club_invite($1)", [memberCode]));
});

afterAll(async () => {
  await db?.close();
});

describe("club color", () => {
  const color = (viewer: string) => db.as(viewer, (q) => q<{ color: string | null }>("select color from public.clubs where id = $1", [clubId]));
  const paint = (user: string, value: string | null) => db.as(user, (q) => q<{ id: string }>("update public.clubs set color = $2 where id = $1 returning id", [clubId, value]));

  it("matches the emblem until the owner or an admin picks one, and can go back to it", async () => {
    expect(await color(member)).toEqual([{ color: null }]);
    expect(await paint(owner, "#1f3a68")).toHaveLength(1);
    expect(await color(member)).toEqual([{ color: "#1f3a68" }]);
    expect(await paint(admin, "#c1fffe")).toHaveLength(1);
    expect(await color(owner)).toEqual([{ color: "#c1fffe" }]);
    expect(await paint(owner, null)).toHaveLength(1);
    expect(await color(member)).toEqual([{ color: null }]);
  });

  it("can't be changed by a member or anyone outside, or seen from outside", async () => {
    expect(await paint(member, "#1f3a68")).toHaveLength(0);
    expect(await paint(outsider, "#1f3a68")).toHaveLength(0);
    expect(await color(outsider)).toHaveLength(0);
  });

  it("takes only a color as #rrggbb in lowercase", async () => {
    for (const wrong of ["red", "#FFF", "#1F3A68", "#1f3a6", "#1f3a68ff", "#1f3a68\n", ""]) await expectRefused(paint(owner, wrong));
  });
});

describe("club look", () => {
  it("starts with no emblem and no motto", async () => {
    expect(await read(member)).toEqual([{ emblem: null, motto: null }]);
  });

  it("is set by the owner and admins, and read by members", async () => {
    expect(await save(owner, { emblem, motto: "One more chapter" })).toHaveLength(1);
    expect(await read(member)).toEqual([{ emblem, motto: "One more chapter" }]);
    expect(await save(admin, { emblem: { frame: "plate", ink: "navy", motif: "moon" }, motto: null })).toHaveLength(1);
    expect(await read(owner)).toEqual([{ emblem: { frame: "plate", ink: "navy", motif: "moon" }, motto: null }]);
  });

  it("can't be changed by a member or seen by someone outside the club", async () => {
    expect(await save(member, { emblem, motto: "Mine now" })).toHaveLength(0);
    expect(await save(outsider, { emblem, motto: "Mine now" })).toHaveLength(0);
    expect(await read(outsider)).toHaveLength(0);
    expect(await read(owner)).toEqual([{ emblem: { frame: "plate", ink: "navy", motif: "moon" }, motto: null }]);
  });

  it("refuses an emblem that isn't a bookplate and a motto that isn't one short line", async () => {
    await expectRefused(save(owner, { emblem: { frame: "star", ink: "navy", motif: "moon" }, motto: null }));
    await expectRefused(save(owner, { emblem: { frame: "round", ink: "navy" }, motto: null }));
    await expectRefused(save(owner, { emblem: { frame: "round", ink: "navy", initials: "KKK" }, motto: null }));
    await expectRefused(save(owner, { emblem: null, motto: "" }));
    await expectRefused(save(owner, { emblem: null, motto: " padded " }));
    await expectRefused(save(owner, { emblem: null, motto: "two\nlines" }));
    await expectRefused(save(owner, { emblem: null, motto: "x".repeat(61) }));
    expect(await save(owner, { emblem: null, motto: "x".repeat(60) })).toHaveLength(1);
  });

  it("shows on the invite a code holder opens, signed out too, and nothing for a bad code", async () => {
    await save(owner, { emblem, motto: "One more chapter" });
    const preview = await db.as(null, (q) => q("select * from public.preview_club_invite($1)", [memberCode]));
    expect(preview).toEqual([expect.objectContaining({ club_name: "Tuesday Readers", role: "member", emblem, motto: "One more chapter" })]);
    const signedIn = await db.as(outsider, (q) => q("select emblem, motto from public.preview_club_invite($1)", [memberCode.toLowerCase()]));
    expect(signedIn).toEqual([{ emblem, motto: "One more chapter" }]);
    expect(await db.as(null, (q) => q("select * from public.preview_club_invite('NOPE')"))).toHaveLength(0);
  });
});
