import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let viewer: string;

beforeAll(async () => {
  db = await createTestDb();
  viewer = await db.createUser("viewer@example.com");
});

afterAll(async () => {
  await db?.close();
});

const profileOf = async (id: string) =>
  (await db.admin<{ username: string; display_name: string }>("select username, display_name from public.profiles where id = $1", [id]))[0];

describe("profiles wait for a confirmed email", () => {
  it("makes no profile when someone only types an email", async () => {
    const typo = await db.createUser("jane.doe@example.com", {}, { confirmed: false });
    expect(await profileOf(typo)).toBeUndefined();
    // Nothing for another signed-in person to find, by name or by username.
    const seen = await db.as(viewer, (q) => q("select id from public.profiles where username like 'janedoe%' or display_name ilike '%jane%'"));
    expect(seen).toEqual([]);
  });

  it("makes the profile when the code is entered", async () => {
    const id = await db.createUser("sam.reader@example.com", {}, { confirmed: false });
    expect(await profileOf(id)).toBeUndefined();
    await db.admin("update auth.users set email_confirmed_at = now() where id = $1", [id]);
    expect(await profileOf(id)).toEqual({ username: "samreader", display_name: "sam.reader" });
  });

  it("makes the profile at once for an account that arrives confirmed", async () => {
    const id = await db.createUser("apple.person@example.com", { full_name: "Apple Person" });
    expect(await profileOf(id)).toEqual({ username: "appleperson", display_name: "Apple Person" });
  });

  it("makes the profile on a first sign-in even if the email was never marked confirmed", async () => {
    const id = await db.createUser("legacy@example.com", {}, { confirmed: false });
    await db.admin("update auth.users set last_sign_in_at = now() where id = $1", [id]);
    expect((await profileOf(id)).username).toBe("legacy");
  });

  it("never makes a second profile or touches an existing one", async () => {
    const id = await db.createUser("keeper@example.com");
    await db.admin("update public.profiles set username = 'keeper_chosen', display_name = 'Keeper' where id = $1", [id]);
    // Later sign-ins and a repeated confirmation leave it alone.
    await db.admin("update auth.users set last_sign_in_at = now() where id = $1", [id]);
    await db.admin("update auth.users set email_confirmed_at = null where id = $1", [id]);
    await db.admin("update auth.users set email_confirmed_at = now(), last_sign_in_at = now() where id = $1", [id]);
    expect(await profileOf(id)).toEqual({ username: "keeper_chosen", display_name: "Keeper" });
    const [{ n }] = await db.admin<{ n: number }>("select count(*)::int as n from public.profiles where id = $1", [id]);
    expect(n).toBe(1);
  });

  it("leaves the username free for the person who really owns the address", async () => {
    await db.createUser("robin@typo.example", {}, { confirmed: false });
    const real = await db.createUser("robin@example.com");
    expect((await profileOf(real)).username).toBe("robin");
  });
});

describe("purge_unconfirmed_signups", () => {
  it("removes only sign-ups that went a day without being confirmed or used", async () => {
    const stale = await db.createUser("stale@example.com", {}, { confirmed: false });
    const fresh = await db.createUser("fresh@example.com", {}, { confirmed: false });
    const member = await db.createUser("member@example.com");
    const signedIn = await db.createUser("signed-in@example.com", {}, { confirmed: false });
    await db.admin("update auth.users set last_sign_in_at = now() where id = $1", [signedIn]);
    await db.admin("update auth.users set created_at = now() - interval '25 hours' where id = any($1)", [[stale, member, signedIn]]);
    await db.admin("update auth.users set created_at = now() - interval '23 hours' where id = $1", [fresh]);

    const before = await db.admin<{ id: string }>("select id from auth.users where email_confirmed_at is null and last_sign_in_at is null and created_at < now() - interval '24 hours'");
    const [{ removed }] = await db.admin<{ removed: number }>("select app.purge_unconfirmed_signups() as removed");
    expect(removed).toBe(before.length);
    expect(before.map((r) => r.id)).toContain(stale);

    const left = (await db.admin<{ id: string }>("select id from auth.users where id = any($1)", [[stale, fresh, member, signedIn]])).map((r) => r.id);
    expect(left).not.toContain(stale);
    expect(left).toEqual(expect.arrayContaining([fresh, member, signedIn]));
    expect(await profileOf(member)).toBeDefined();
    expect(await profileOf(signedIn)).toBeDefined();
  });

  it("is not callable by visitors or signed-in people", async () => {
    await expect(db.as(null, (q) => q("select app.purge_unconfirmed_signups()"))).rejects.toThrow();
    await expect(db.as(viewer, (q) => q("select app.purge_unconfirmed_signups()"))).rejects.toThrow();
  });
});
