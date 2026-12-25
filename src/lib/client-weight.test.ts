import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join, relative } from "node:path";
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

/**
 * A server file that reads a text or number out of a "use client" file doesn't get the value. The
 * page carries a pointer to the client file instead, and React has to stop and wait for it. The theme
 * script in <head> did that, and once in a while the whole page was drawn twice (React error 418).
 * Components are fine: they are meant to travel as pointers.
 */
describe("server files take only components from client files", () => {
  const isComponent = (name: string) => /^[A-Z][A-Za-z0-9]*$/.test(name) && /[a-z]/.test(name);

  it("keep shared values in a file without \"use client\"", () => {
    const clients = new Set(clientFiles);
    const offenders = files("src").filter((path) => !clients.has(path)).flatMap((path) =>
      [...readFileSync(path, "utf8").matchAll(/^import\s+(?!type\b)[^;]*?\{([^}]*)\}\s+from\s+"([^"]+)";/gm)].flatMap(([, names, specifier]) => {
        const target = resolve(specifier.startsWith(".") ? `@/${relative("src", join(dirname(path), specifier))}` : specifier);
        if (!target || !clients.has(target)) return [];
        return names
          .split(",")
          .map((part) => part.trim())
          .filter((part) => part && !part.startsWith("type ") && !isComponent(part.split(" ")[0]))
          .map((name) => `${path} reads ${name} from ${target}`);
      }),
    );
    expect(offenders).toEqual([]);
  });
});
