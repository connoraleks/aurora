import { readFileSync } from "node:fs";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;

/** What the API's two roles hold on a public table beyond reading and writing rows. */
const extras = (table?: string) =>
  db.admin<{ grantee: string; table_name: string; privilege_type: string }>(
    `select grantee, table_name, privilege_type from information_schema.role_table_grants
      where table_schema = 'public' and grantee in ('anon', 'authenticated')
        and privilege_type not in ('SELECT', 'INSERT', 'UPDATE', 'DELETE')
        and ($1::text is null or table_name = $1)`,
    [table ?? null],
  );

beforeAll(async () => {
  db = await createTestDb();
});
afterAll(() => db.close());

describe("what the API's roles may do to a table", () => {
  it("is rows only: no truncate, references or trigger on any table", async () => {
    expect(await extras()).toEqual([]);
  });

  it("the cleanup undoes the platform's default grants, for tables that exist and tables made later", async () => {
    // What Supabase sets up before any migration runs: every new table hands these out.
    await db.admin("alter default privileges in schema public grant truncate, references, trigger on tables to anon, authenticated");
    await db.admin("create table public.zz_before (id int)");
    expect((await extras("zz_before")).map((g) => g.privilege_type).sort()).toEqual(["REFERENCES", "REFERENCES", "TRIGGER", "TRIGGER", "TRUNCATE", "TRUNCATE"]);

    await db.admin(readFileSync(new URL("../migrations/20270319000100_api_table_privileges.sql", import.meta.url), "utf8"));
    await db.admin("create table public.zz_after (id int)");
    expect(await extras()).toEqual([]);
    await expect(db.as(null, (q) => q("truncate public.zz_before"))).rejects.toThrow(/permission denied/);

    await db.admin("drop table public.zz_before, public.zz_after");
  });
});
