/**
 * Database test harness. Creates a throwaway database, applies the Supabase shim and
 * every migration in order, and lets tests run queries as a specific signed-in user
 * (role `authenticated` + JWT claims) so RLS policies are exercised for real.
 *
 * TEST_DATABASE_URL must point at a Postgres 15+ server where the user can CREATE DATABASE.
 */
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { Client, type QueryResultRow } from "pg";

const ADMIN_URL = process.env.TEST_DATABASE_URL ?? "postgres://postgres@127.0.0.1:54329/postgres";
const SUPABASE_DIR = join(__dirname, "..");

export type Query = <T extends QueryResultRow = QueryResultRow>(sql: string, params?: unknown[]) => Promise<T[]>;

export interface TestDb {
  /** Superuser query, bypasses RLS. For setup only. */
  admin: Query;
  /**
   * A signed-up person. Confirmed by default (they entered their emailed code), which is when
   * their profile is made; `confirmed: false` is someone who only typed an email.
   */
  createUser(email: string, meta?: Record<string, unknown>, options?: { confirmed?: boolean }): Promise<string>;
  /** Run `fn` as the given user (or signed out when null) in a transaction that commits on success. */
  as<T>(userId: string | null, fn: (q: Query) => Promise<T>): Promise<T>;
  /** Run `fn` as the website's server (role `service_role`, no signed-in user). */
  asServer<T>(fn: (q: Query) => Promise<T>): Promise<T>;
  close(): Promise<void>;
}

export async function createTestDb(): Promise<TestDb> {
  const name = `aurora_test_${process.pid}_${Math.random().toString(36).slice(2, 8)}`;
  const root = new Client({ connectionString: ADMIN_URL });
  await root.connect();
  await root.query(`create database ${name}`);
  await root.end();

  const url = new URL(ADMIN_URL);
  url.pathname = `/${name}`;
  const client = new Client({ connectionString: url.toString() });
  await client.connect();

  await client.query(readFileSync(join(SUPABASE_DIR, "tests", "supabase-shim.sql"), "utf8"));
  const migrationsDir = join(SUPABASE_DIR, "migrations");
  for (const file of readdirSync(migrationsDir).filter((f) => f.endsWith(".sql")).sort()) {
    try {
      await client.query(readFileSync(join(migrationsDir, file), "utf8"));
    } catch (error) {
      throw new Error(`Migration ${file} failed: ${(error as Error).message}`);
    }
  }

  const admin: Query = async (sql, params) => (await client.query(sql, params)).rows;

  return {
    admin,
    async createUser(email, meta = {}, options = {}) {
      const [row] = await admin<{ id: string }>(
        "insert into auth.users (email, raw_user_meta_data, email_confirmed_at) values ($1, $2, case when $3 then now() end) returning id",
        [email, meta, options.confirmed !== false],
      );
      return row.id;
    },
    async as(userId, fn) {
      await client.query("begin");
      try {
        if (userId) {
          await client.query("set local role authenticated");
          await client.query("select set_config('request.jwt.claims', $1, true)", [
            JSON.stringify({ sub: userId, role: "authenticated" }),
          ]);
        } else {
          await client.query("set local role anon");
        }
        const result = await fn(admin);
        await client.query("commit");
        return result;
      } catch (error) {
        await client.query("rollback");
        throw error;
      }
    },
    async asServer(fn) {
      await client.query("begin");
      try {
        await client.query("set local role service_role");
        const result = await fn(admin);
        await client.query("commit");
        return result;
      } catch (error) {
        await client.query("rollback");
        throw error;
      }
    },
    async close() {
      await client.end();
      const cleanup = new Client({ connectionString: ADMIN_URL });
      await cleanup.connect();
      await cleanup.query(`drop database if exists ${name} with (force)`);
      await cleanup.end();
    },
  };
}
