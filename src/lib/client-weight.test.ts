import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Keeps two big libraries out of the code every page loads (performance audit 2026-12-17):
 *  - zod (~30 KB gzipped): a client component may only import a zod module's types; shared
 *    numbers live in src/domain/limits.ts.
 *  - supabase-js (~70 KB gzipped): client components load it on first use through
 *    `browserClient()` (src/lib/supabase/lazy-client.ts), never with the page.
 * Checks each client component's own imports (one level deep), which is where both crept in.
 */
function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.tsx?$/.test(name) && !name.includes(".test.") ? [path] : [];
  });
}

function resolve(specifier: string): string | null {
  if (!specifier.startsWith("@/")) return null;
  const base = join("src", specifier.slice(2));
  for (const candidate of [`${base}.ts`, `${base}.tsx`, join(base, "index.ts")]) {
    if (existsSync(candidate)) return candidate;
  }
  return null;
}

/** Value (not `import type`) imports of a file. */
function valueImports(source: string): string[] {
  const out: string[] = [];
  for (const match of source.matchAll(/^import\s+(?!type\b)([^;]*?)\s+from\s+"([^"]+)";/gm)) {
    const clause = match[1].trim();
    // `import { type A, type B } from` brings in nothing at runtime.
    if (/^\{[^}]*\}$/.test(clause) && clause.slice(1, -1).split(",").every((part) => /^\s*type\s/.test(part) || !part.trim())) continue;
    out.push(match[2]);
  }
  return out;
}

const clientFiles = files("src").filter((path) => /^\s*["']use client["']/.test(readFileSync(path, "utf8")));

describe("client components stay light", () => {
  it("finds client components", () => {
    expect(clientFiles.length).toBeGreaterThan(20);
  });

  it("don't import zod, directly or through a module that uses it", () => {
    const offenders = clientFiles.flatMap((path) =>
      valueImports(readFileSync(path, "utf8")).flatMap((specifier) => {
        if (specifier === "zod") return [`${path} imports zod`];
        const target = resolve(specifier);
        if (!target || /^\s*["']use (client|server)["']/.test(readFileSync(target, "utf8"))) return [];
        return valueImports(readFileSync(target, "utf8")).includes("zod") ? [`${path} -> ${specifier} (uses zod)`] : [];
      }),
    );
    expect(offenders).toEqual([]);
  });

  it("load supabase-js on first use, not with the page", () => {
    const offenders = clientFiles.filter(
      (path) => !path.endsWith("lazy-client.ts") && valueImports(readFileSync(path, "utf8")).includes("@/lib/supabase/client"),
    );
    expect(offenders).toEqual([]);
  });
});
