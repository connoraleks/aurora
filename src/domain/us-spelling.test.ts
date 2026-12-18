import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Book Worms speaks US English. This scans the text people read (string literals and JSX text
 * on the web, string literals on iPhone and in widgets) for British spellings, so a stray
 * "favourite" or "organised" doesn't ship again. Comments and code names are left alone.
 */
const BRITISH: [RegExp, string][] = [
  [/\bcolour(s|ed|ing|ful)?\b/i, "color"],
  [/\bfavourit(e|es|ed|ism)\b/i, "favorite"],
  [/\bgrey(s|ed)?\b/i, "gray"],
  [/\bcentre(s|d)?\b/i, "center"],
  [/\b\w*(organis|recognis|realis|customis|personalis|prioritis|apologis|summaris|categoris|memoris|optimis|authoris|finalis|synchronis|minimis|maximis|visualis|criticis|normalis)(e|es|ed|ing|ation|ations|er|ers)\b/i, "-ize"],
  [/\bcancell(ed|ing)\b/i, "canceled / canceling"],
  [/\b(neighbour|behaviour|honour|humour|harbour|labour|flavour|rumour)s?\b/i, "-or"],
  [/\bcatalogues?\b/i, "catalog"],
  [/\blicence\b/i, "license"],
  [/\btravell(er|ers|ed|ing)\b/i, "traveler"],
  [/\b(defence|offence)\b/i, "defense / offense"],
  [/\b(whilst|amongst|learnt|spelt)\b/i, "while / among / learned / spelled"],
  [/\bjudgement\b/i, "judgment"],
];

const ROOTS = ["src", "ios/Aurora", "ios/AuroraWidgets", "ios/AuroraShare", "ios/Shared"];
const SKIP = /\.test\.|Tests\/|\/Debug\/|ReaderKit\//;

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.(tsx?|swift)$/.test(name) && !SKIP.test(path) ? [path] : [];
  });
}

/** The visible text on a line: quoted strings, and JSX text in .tsx files. */
function visibleText(line: string, tsx: boolean): string[] {
  const trimmed = line.trim();
  if (/^(\/\/|\*|\/\*|\{\/\*)/.test(trimmed) || line.includes("spelling-ok")) return [];
  const out = [...line.matchAll(/"((?:[^"\\]|\\.)*)"|`((?:[^`\\]|\\.)*)`/g)]
    .map((m) => m[1] ?? m[2] ?? "")
    // Code inside a string (Swift \(…), JS ${…}) is not text.
    .map((text) => text.replace(/\\\([^)]*\)|\$\{[^}]*\}/g, ""));
  // A line of plain words inside JSX: no code punctuation, at least two words.
  if (tsx && !/[=;(){}]|^import|^export|^const|^let|^return/.test(trimmed) && /^[A-Za-z&][^<>]*\s\S/.test(trimmed)) {
    out.push(trimmed);
  }
  return out;
}

describe("user-facing text uses US spelling", () => {
  it("has no British spellings", () => {
    const hits: string[] = [];
    for (const root of ROOTS) {
      for (const file of files(root)) {
        readFileSync(file, "utf8")
          .split("\n")
          .forEach((line, i) => {
            for (const text of visibleText(line, file.endsWith(".tsx"))) {
              for (const [pattern, us] of BRITISH) {
                const m = text.match(pattern);
                if (m) hits.push(`${file}:${i + 1} "${m[0]}" (use ${us})`);
              }
            }
          });
      }
    }
    expect(hits).toEqual([]);
  });
});
