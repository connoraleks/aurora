import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// The sample content for the App Review demo account (supabase/app-review) is run by hand on
// the live database, so this keeps it working as the schema moves on.

const EMAIL = "app-review-demo@example.com";
const BUDDY = "7ed36320-d979-4b33-8055-653b526477ea";
const CLUB = "8e6cc6fe-3917-4f19-9153-ad4ae5c4dd42";

/** The script as committed, pointed at the test's demo account instead of the real one. */
function script(name: string): string {
  const sql = readFileSync(join(__dirname, "..", "app-review", name), "utf8");
  const hash = createHash("sha256").update(EMAIL).digest("hex");
  const pointed = sql.replace(/c_reviewer_hash constant text := '[0-9a-f]{64}'/, `c_reviewer_hash constant text := '${hash}'`);
  expect(pointed).not.toBe(sql);
  return pointed;
}

let db: TestDb;
let reviewer: string;
let stranger: string;

const count = async (sql: string, params: unknown[] = []) => Number((await db.admin<{ n: string }>(sql, params))[0].n);

beforeAll(async () => {
  db = await createTestDb();
  reviewer = await db.createUser(EMAIL, { full_name: "Review Demo" });
  stranger = await db.createUser("app-review-stranger@example.com");
  // Something of the reviewer's own, which neither script may touch.
  await db.as(reviewer, async (q) => {
    const [{ id }] = await q<{ id: string }>("select public.upsert_book('My Own Book', array['Me']) as id");
    await q("insert into public.user_books (book_id, status) values ($1, 'want_to_read')", [id]);
  });
  await db.admin(script("seed.sql"));
});

afterAll(async () => {
  await db?.close();
});

describe("App Review sample content", () => {
  it("fills the demo account's library across every status", async () => {
    const rows = await db.admin<{ status: string; n: string }>(
      "select status, count(*) as n from public.user_books where user_id = $1 and external_id = 'app-review-sample' group by status",
      [reviewer],
    );
    const byStatus = Object.fromEntries(rows.map((r) => [r.status, Number(r.n)]));
    expect(byStatus).toEqual({ want_to_read: 3, reading: 2, finished: 8, did_not_finish: 1 });
    expect(await count("select count(*) as n from public.quotes where user_id = $1", [reviewer])).toBe(4);
    expect(
      await count(
        "select count(*) as n from public.user_books where user_id = $1 and own_series_name = 'Sherlock Holmes'",
        [reviewer],
      ),
    ).toBe(4);
  });

  it("gives the reviewer a club with another member, and hides the comment ahead of them", async () => {
    const seen = await db.as(reviewer, (q) =>
      q<{ author_id: string }>("select author_id from public.comments where club_id = $1", [CLUB]),
    );
    expect(seen).toHaveLength(6);
    expect(seen.some((c) => c.author_id === BUDDY)).toBe(true);
    expect(await count("select count(*) as n from public.comments where club_id = $1", [CLUB])).toBe(7);
    expect(await count("select count(*) as n from public.polls where club_id = $1", [CLUB])).toBe(1);
    const [member] = await db.admin<{ username: string; display_name: string }>(
      "select username, display_name from public.profiles where id = $1",
      [BUDDY],
    );
    expect(member).toEqual({ username: "maya_reed", display_name: "Maya Reed" });
    // The owner joined before the sample comments, so Home counts them as new.
    expect(
      await count(
        `select count(*) as n from public.comments c join public.club_memberships m on m.club_id = c.club_id
         where c.club_id = $1 and m.user_id = $2 and c.author_id <> $2 and c.created_at > m.joined_at`,
        [CLUB, reviewer],
      ),
    ).toBeGreaterThan(0);
    // Two copies carry chosen art in place of the catalog's plain bindings.
    expect(
      await count("select count(*) as n from public.user_books where user_id = $1 and cover_url is not null", [reviewer]),
    ).toBe(2);
    expect(await count("select count(*) as n from public.meetings where club_id = $1 and starts_at > now()", [CLUB])).toBe(1);
  });

  it("pushes and emails nothing, and keeps the sample member out of people search", async () => {
    expect(await count("select count(*) as n from public.notifications where delivered_at is null")).toBe(0);
    expect(await count("select count(*) as n from public.notifications where user_id = $1 and read_at is null", [reviewer])).toBeGreaterThan(0);
    const [buddy] = await db.admin<{ onboarded_at: string | null; encrypted_password: string | null }>(
      "select p.onboarded_at, u.encrypted_password from public.profiles p join auth.users u on u.id = p.id where p.id = $1",
      [BUDDY],
    );
    expect(buddy).toEqual({ onboarded_at: null, encrypted_password: null });
    // Nobody outside the club sees it or its members' shelves.
    const outside = await db.as(stranger, (q) => q("select id from public.clubs where id = $1", [CLUB]));
    expect(outside).toHaveLength(0);
  });

  it("refuses to run twice, and cleanup removes only what it added", async () => {
    await expect(db.admin(script("seed.sql"))).rejects.toThrow(/already there/);
    await db.admin("rollback");

    await db.admin(script("cleanup.sql"));
    expect(await count("select count(*) as n from auth.users where id = $1", [BUDDY])).toBe(0);
    expect(await count("select count(*) as n from public.clubs where id = $1", [CLUB])).toBe(0);
    expect(await count("select count(*) as n from public.user_books where user_id = $1", [reviewer])).toBe(1);
    expect(await count("select count(*) as n from public.quotes where user_id = $1", [reviewer])).toBe(0);
    expect(await count("select count(*) as n from public.notifications where user_id = $1", [reviewer])).toBe(0);

    // And it can go back in afterwards.
    await db.admin(script("cleanup.sql"));
    await db.admin(script("seed.sql"));
    expect(await count("select count(*) as n from public.club_memberships where club_id = $1", [CLUB])).toBe(2);
  });
});
