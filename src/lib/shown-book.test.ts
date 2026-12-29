import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import * as reads from "./reads";
import { SHOWN_COVER } from "./shown-book";

/**
 * Which cover a book shows is answered once, in the database (see ./shown-book.ts). This
 * reads the website's and the iPhone app's source and fails when a query takes the
 * catalog's cover (books.cover_url) directly, which is how the Theme menu, friends' quotes,
 * notes and duels came to show the wrong cover: each query swapped the right one in by hand,
 * and some forgot.
 *
 * When this fails on your new query:
 *   - under a row that ties a reader or a club to a book, embed `book:shown_book(...)`;
 *   - for a book on its own, select `cover_url:shown_cover` (SHOWN_COVER);
 *   - only if the screen really means the catalog's cover, add the file below with why.
 */

/** Files that may read the catalog's cover, how many times, and why. */
const CATALOG_COVER_READS: Record<string, { reads: number; why: string }> = {
  "src/app/(app)/books/[bookId]/cover/page.tsx": { reads: 1, why: "the cover picker shows the catalog's cover as the one to go back to" },
  "src/app/api/v1/books/[bookId]/covers/route.ts": { reads: 1, why: "the cover picker's choices, for the iPhone app" },
  "src/lib/covers.ts": { reads: 1, why: "cover repair: finds catalog rows with no cover and fills them in" },
  "src/lib/data.ts": { reads: 1, why: "series gaps: books of your series that you do not have (up to 1,000 rows)" },
  "src/lib/discovery.ts": { reads: 2, why: "Discover and For you: books you do not have, straight from the catalog" },
  "src/lib/series.ts": { reads: 1, why: "series books you may not have: they go through wearLibraryCovers last" },
  "src/lib/suggested-covers.ts": { reads: 1, why: "suggested books you do not have: shows the cover adding one would give you" },
  "ios/Aurora/Services/AuroraAPI.swift": {
    reads: 1,
    why: "your own library on the phone needs your pick and the catalog's cover apart: a book file you added shows its own cover between the two (ShelfEntry.coverUrl, WidgetSync.coverSource)",
  },
  "ios/Aurora/Shelf/SeriesShelf.swift": { reads: 1, why: "series gaps: books of your series that you do not have" },
};

const SKIP_DIRS = /^(node_modules|\.next|build|Packages|AuroraTests|Debug|Preview Content)$/;

function sources(dir: string, extensions: string[], out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) {
      if (!SKIP_DIRS.test(name)) sources(path, extensions, out);
    } else if (extensions.some((e) => name.endsWith(e)) && !/\.test\.tsx?$/.test(name)) {
      out.push(path);
    }
  }
  return out;
}

/**
 * The file with its own string constants written out where they are used, so a column list
 * kept in a constant (`${BOOK_COLUMNS}`, `\(bookColumns)`) is checked like one typed in place.
 */
export function expanded(source: string): string {
  // The lists both apps share (./reads.ts) count as written where they are used.
  const constants = new Map<string, string>([["SHOWN_COVER", SHOWN_COVER], ...(Object.entries(reads) as [string, string][])]);
  const swiftName = (name: string) => name.toLowerCase().replace(/_([a-z0-9])/g, (_, letter: string) => letter.toUpperCase());
  for (const [name, list] of Object.entries(reads) as [string, string][]) {
    source = source.replaceAll(`\\(Reads.${swiftName(name)})`, list).replaceAll(`Reads.${swiftName(name)}`, `"${list}"`);
  }
  const declaration = /(?:const|let|var)\s+(\w+)(?::\s*String)?\s*=\s*(?:"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\]|\\.)*)`)/g;
  for (const m of source.matchAll(declaration)) constants.set(m[1], m[2] ?? m[3]);
  // A constant handed over whole: `.select(BOOK_COLUMNS)`.
  let text = source.replace(/\.select\(\s*(\w+)\s*([,)])/g, (whole, name, end) =>
    constants.has(name) ? `.select("${constants.get(name)}"${end}` : whole,
  );
  for (let pass = 0; pass < 4; pass++) {
    text = text.replace(/\$\{(\w+)\}|\\\((\w+)\)/g, (whole, ts, swift) => constants.get(ts ?? swift) ?? whole);
  }
  return text;
}

/** What sits between the parenthesis at `open` and its match, with any nested groups removed. */
function topLevel(text: string, open: number): string {
  let depth = 0;
  let out = "";
  for (let i = open; i < text.length; i++) {
    const c = text[i];
    if (c === "(") depth++;
    else if (c === ")") {
      depth--;
      if (depth === 0) return out;
    } else if (depth === 1) out += c;
  }
  return out;
}

const BARE_COVER = /(?<![\w:])cover_url\b(?!\s*:\s*shown_cover)/;

/** How many times this source asks the database for the catalog's cover directly. */
export function catalogCoverReads(source: string): number {
  const text = expanded(source);
  let reads = 0;
  // An embedded books row: `book:books(...)`, `books!inner(...)`, `book:book_id(...)`.
  for (const m of text.matchAll(/(?<![\w.])(?:books|book_id)(?:![\w]+)*\(/g)) {
    if (BARE_COVER.test(topLevel(text, m.index + m[0].length - 1))) reads++;
  }
  // The books table itself: `.from("books")` and the select that follows it.
  for (const m of text.matchAll(/\.from\(\s*"books"\s*\)/g)) {
    const rest = text.slice(m.index + m[0].length, m.index + m[0].length + 500);
    const select = rest.match(/^[\s\S]{0,80}?\.select\(\s*(?:"((?:[^"\\]|\\.)*)"|`((?:[^`\\]|\\.)*)`)/);
    const columns = select?.[1] ?? select?.[2];
    if (columns && BARE_COVER.test(topLevel(`(${columns})`, 0))) reads++;
  }
  return reads;
}

describe("the check itself", () => {
  it("sees a direct read, through an embed, a table read or a constant", () => {
    expect(catalogCoverReads('q.select("id, book:books(id, title, cover_url)")')).toBe(1);
    expect(catalogCoverReads('q.select("id, book:books!inner(id, cover_url, title)")')).toBe(1);
    expect(catalogCoverReads('supabase.from("books").select("id, title, cover_url").eq("id", id)')).toBe(1);
    expect(catalogCoverReads('const COLUMNS = "id, cover_url";\nq.select(`book:books(${COLUMNS})`)')).toBe(1);
    expect(catalogCoverReads('let columns = "id, title, cover_url"\n.select("book:books(\\(columns))")')).toBe(1);
    expect(catalogCoverReads('const COLUMNS = "id, cover_url";\nsupabase.from("books").select(COLUMNS)')).toBe(1);
    // A list both apps share, used by name on either side.
    expect(catalogCoverReads('supabase.from("books").select(SERIES_BOOK_COLUMNS)')).toBe(1);
    expect(catalogCoverReads('client.from("books").select(Reads.seriesBookColumns)')).toBe(1);
  });

  it("lets the shared answer and other tables' own columns through", () => {
    expect(catalogCoverReads('q.select("id, book:shown_book(id, title, cover_url)")')).toBe(0);
    expect(catalogCoverReads('q.select("id, book:shown_book!inner(id, title, cover_url)")')).toBe(0);
    expect(catalogCoverReads('q.select("book:books(id, title, cover_url:shown_cover)")')).toBe(0);
    expect(catalogCoverReads('supabase.from("books").select(`id, ${SHOWN_COVER}`)')).toBe(0);
    expect(catalogCoverReads('supabase.from("user_books").select("id, cover_url")')).toBe(0);
    expect(catalogCoverReads('supabase.from("books").select("id, copies:user_books(cover_url)")')).toBe(0);
    expect(catalogCoverReads('supabase.from("books").select("page_count").eq("id", id)')).toBe(0);
    expect(catalogCoverReads('supabase.from("books").select(BOOK_CARD_COLUMNS)')).toBe(0);
    expect(catalogCoverReads('client.from("club_books").select(Reads.clubBookColumns)')).toBe(0);
  });
});

describe("no screen picks a book's cover by hand", () => {
  const found: Record<string, number> = {};
  for (const [root, extensions] of [
    ["src", [".ts", ".tsx"]],
    ["ios", [".swift"]],
  ] as const) {
    for (const path of sources(root, [...extensions])) {
      const reads = catalogCoverReads(readFileSync(path, "utf8"));
      if (reads) found[path] = reads;
    }
  }

  it("only the listed places read the catalog's cover directly", () => {
    const allowed = Object.fromEntries(Object.entries(CATALOG_COVER_READS).map(([path, { reads }]) => [path, reads]));
    expect(found).toEqual(allowed);
  });

  it("every listed place says why", () => {
    for (const [path, { why }] of Object.entries(CATALOG_COVER_READS)) expect(why.length, path).toBeGreaterThan(20);
  });
});
