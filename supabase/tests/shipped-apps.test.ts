import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { OLDEST_IOS_VERSION } from "../../src/domain/app-update";
import { compareVersions } from "../../src/domain/app-store-updates.mjs";
import { callArguments, readsOf, sources, topLevel } from "../../src/lib/shared-reads";
import { createTestDb, type TestDb } from "./harness";

/**
 * Every phone talks to the one live database, also those that haven't updated. So a migration must
 * leave what each released iPhone app asks for: the columns it reads, the functions it calls with
 * the names it gives their arguments, and the tables it writes to directly.
 *
 * The releases are the tags the release script makes (testflight/<version>-<build>), so a new one is
 * checked from the day it is out. When this fails, keep the old column or function beside the new
 * one. Only when that can't be done, raise OLDEST_IOS_VERSION (src/domain/app-update.ts): those
 * versions are then asked to update.
 *
 * It doesn't see everything: an answer whose shape changed, columns written or filtered by, and the
 * website's own API pass unseen.
 */

const ROOT = join(__dirname, "../..");
const git = (...args: string[]) => execFileSync("git", args, { cwd: ROOT, encoding: "utf8" });

const releases = git("tag", "--list", "testflight/*", "--sort=v:refname")
  .split("\n")
  .filter(Boolean)
  .map((tag) => ({ tag, version: tag.replace("testflight/", "").replace(/-\d+$/, "") }))
  .filter(({ version }) => compareVersions(version, OLDEST_IOS_VERSION) >= 0);

type Fn = { name: string; args: string[]; optional: number; allowed: boolean };

/** Calls of a database function, by its name or through a helper that is handed the name (`lend("open_book_file", ...)`). */
function calls(texts: string[]) {
  const helpers = new Set(["\\.rpc"]);
  for (const text of texts) {
    for (const m of text.matchAll(/\bfunc\s+(\w+)(?:<[^>]*>)?\(_ (\w+): String\b[^}]*?\.rpc\(\2\b/g)) helpers.add(`\\b${m[1]}`);
  }
  const call = new RegExp(`(?:${[...helpers].join("|")})\\(`, "g");
  return texts.flatMap((text) =>
    [...text.matchAll(call)].flatMap((m) => {
      const [name = "", params = ""] = topLevel(callArguments(text, m.index + m[0].length));
      // `rpc(paused ? "a" : "b")` names two.
      const names = [...name.matchAll(/"(\w+)"/g)].map((n) => n[1]);
      // `params: Params(p_a: a, p_b: b)` or `params: ["p_a": a]`. Ones made elsewhere aren't followed.
      const inside = /^(?:params:\s*)?(?:[\w.]+\(|\[)([\s\S]*)[)\]]$/.exec(params)?.[1] ?? "";
      const given = topLevel(inside).flatMap((part) => /^"?(p_\w+)"?\s*:/.exec(part)?.[1] ?? []);
      return names.map((n) => ({ name: n, given }));
    }),
  );
}

describe("iPhone apps people still have", () => {
  let db: TestDb;
  let dir: string;
  let columns: Map<string, boolean>;
  let functions: Map<string, Fn[]>;
  let writable: Set<string>;

  beforeAll(async () => {
    dir = mkdtempSync(join(tmpdir(), "shipped-apps-"));
    db = await createTestDb();
    const cols = await db.admin<{ name: string; allowed: boolean }>(
      `select c.relname || '.' || a.attname as name, has_column_privilege('authenticated', c.oid, a.attnum, 'select') as allowed
       from pg_class c join pg_attribute a on a.attrelid = c.oid
       where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v') and a.attnum > 0 and not a.attisdropped
       union all -- a column worked out by a function of the row, such as books.shown_cover
       select c.relname || '.' || p.proname, has_function_privilege('authenticated', p.oid, 'execute')
       from pg_proc p join pg_class c on c.reltype = p.proargtypes[0]
       where p.pronamespace = 'public'::regnamespace and p.pronargs = 1`,
    );
    columns = new Map(cols.map((c) => [c.name, c.allowed]));
    const fns = await db.admin<Fn>(
      `select proname as name, coalesce(proargnames[1:pronargs], '{}') as args, pronargdefaults as optional,
              has_function_privilege('authenticated', oid, 'execute') as allowed
       from pg_proc where pronamespace = 'public'::regnamespace`,
    );
    functions = Map.groupBy(fns, (f) => f.name);
    const writes = await db.admin<{ name: string }>(
      `select c.relname || '.' || w.what as name
       from pg_class c
       cross join (values ('insert', 'a'), ('update', 'w'), ('delete', 'd')) as w (what, letter)
       where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
         and case w.what when 'delete' then has_table_privilege('authenticated', c.oid, 'delete')
                         else has_any_column_privilege('authenticated', c.oid, w.what) end
         and (not c.relrowsecurity or exists (
           select 1 from pg_policy p where p.polrelid = c.oid and p.polcmd::text in ('*', w.letter)))`,
    );
    writable = new Set(writes.map((w) => w.name));
  });

  afterAll(async () => {
    await db?.close();
    if (dir) rmSync(dir, { recursive: true, force: true });
  });

  it("are known here", () => {
    // None: this copy of the repository came without tags. `git fetch --tags` brings them.
    expect(releases.length).toBeGreaterThan(0);
  });

  it.each(releases)("$tag still finds everything it asks for", ({ tag }) => {
    const root = join(dir, tag.replace("/", "-"));
    execFileSync("sh", ["-c", 'mkdir -p "$2" && git archive "$1" ios | tar -x -C "$2"', "sh", tag, root], { cwd: ROOT });
    const missing: string[] = [];

    const reads = readsOf(join(root, "ios"), [".swift"]);
    for (const [table, asked] of reads.tables) {
      for (const column of asked.keys()) {
        const allowed = columns.get(`${table}.${column}`);
        if (column !== "*" && !allowed) missing.push(`${table}.${column} ${allowed === false ? "may not be read" : "is gone"}`);
      }
    }

    const texts = sources(join(root, "ios"), [".swift"]).map((path) => readFileSync(path, "utf8"));
    for (const { name, given } of calls(texts)) {
      const all = (functions.get(name) ?? []).filter((f) => f.allowed);
      if (!all.length) missing.push(`${name}() ${functions.has(name) ? "may not be called" : "is gone"}`);
      else if (given.length && !all.some((f) => fits(f, given))) missing.push(`${name}() no longer takes ${given.join(", ")}`);
    }

    for (const text of texts) {
      for (const m of text.matchAll(/\.from\("(\w+)"\)\s*\.(insert|update|upsert|delete)\(/g)) {
        // An upsert that leaves a row that is already there alone changes nothing.
        const onlyAdds = callArguments(text, m.index + m[0].length).includes("ignoreDuplicates: true");
        const needs = m[2] !== "upsert" ? [m[2]] : onlyAdds ? ["insert"] : ["insert", "update"];
        for (const what of needs) if (!writable.has(`${m[1]}.${what}`)) missing.push(`${m[1]}: ${what} isn't allowed`);
      }
    }

    expect([...new Set(missing)].sort()).toEqual([]);
    // An empty list proves nothing if the reader stopped understanding the source.
    expect(reads.tables.size).toBeGreaterThan(20);
    expect(reads.functions.size).toBeGreaterThan(30);
  });
});

/** Every argument given has a place, and every one the function insists on is given. */
function fits({ args, optional }: Fn, given: string[]) {
  return given.every((g) => args.includes(g)) && args.slice(0, args.length - optional).every((a) => given.includes(a));
}
