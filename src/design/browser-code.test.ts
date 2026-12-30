import { existsSync, readFileSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * A page sends the browser everything its client components import, and what those import, used or
 * not. The club page once sent every bookplate drawing, the profile prompts and the genre list
 * this way, because a Share button took a file's name from a module that also knew those. The
 * pieces below are on many pages, so they stay off the heavy modules: when this fails, take the
 * few words you need from a smaller file (share-card-files.ts, note-time.ts, club-shared-books.ts).
 */
const src = fileURLToPath(new URL("..", import.meta.url));

const ON_MANY_PAGES = [
  "components/book-menu.tsx",
  "components/club-card-share.tsx",
  "components/header-picture.tsx",
  "components/month-wrap-picker.tsx",
  "components/reply-thread.tsx",
  "components/share-picture.tsx",
  "components/shared-books.tsx",
];

const HEAVY = ["domain/bookplate-motifs.ts", "domain/profile-picture-art.ts", "domain/profile-showcase.ts", "domain/reader-portrait.ts", "domain/genres.ts"];

function find(from: string, asked: string): string | null {
  const base = asked.startsWith("@/") ? join(src, asked.slice(2)) : asked.startsWith(".") ? join(dirname(from), asked) : null;
  if (!base) return null;
  return [base, `${base}.ts`, `${base}.tsx`, join(base, "index.ts")].find((path) => existsSync(path) && statSync(path).isFile()) ?? null;
}

/** What a file imports for real: a type leaves nothing behind, and a server action stays on the server. */
function imports(path: string): string[] {
  const text = readFileSync(path, "utf8");
  if (/^\s*["']use server["']/.test(text)) return [];
  return [...text.matchAll(/^(?:import|export)\s+(?!type\b)([^;]*?)\s*from\s*"([^"]+)"/gm)]
    .filter(([, names]) => !/^\{(?:\s*type\s[^,}]+,?)+\s*\}$/.test(names))
    .flatMap(([, , asked]) => find(path, asked) ?? []);
}

/** The way from `start` to each heavy module it reaches. */
function heavyWays(start: string): string[] {
  const seen = new Set([start]);
  const ways: string[] = [];
  const open = [[start]];
  for (let way = open.pop(); way; way = open.pop()) {
    const here = way[way.length - 1];
    if (HEAVY.some((name) => here === join(src, name))) ways.push(way.map((path) => path.slice(src.length)).join(" > "));
    for (const next of imports(here)) {
      if (seen.has(next)) continue;
      seen.add(next);
      open.push([...way, next]);
    }
  }
  return ways;
}

describe("what a page sends the browser", () => {
  it.each(ON_MANY_PAGES)("%s stays off the heavy modules", (name) => {
    expect(heavyWays(join(src, name))).toEqual([]);
  });

  it("finds a heavy one where it belongs", () => {
    expect(heavyWays(join(src, "app/(app)/profile/customize/bookplate-editor.tsx"))).not.toEqual([]);
  });
});
