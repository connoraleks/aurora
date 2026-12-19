import "server-only";

import { authorKey, isOpenLibraryAuthorKey, parseOpenLibraryAuthors, type Author } from "@/domain/author-search";
import { searchWords } from "@/domain/search";
import { openLibraryJson } from "@/lib/open-library";

/** Author search needs three letters: shorter words match half the catalog. */
export const MIN_AUTHOR_QUERY = 3;

// Most books first: without a sort the catalog's order is arbitrary ("tolk*" lists J.R.R. Tolkien fifth).
const authorsUrl = (q: string) => `https://openlibrary.org/search/authors.json?${new URLSearchParams({ q, limit: "30", sort: "work_count desc" })}`;

/**
 * Authors from Open Library that fit what was typed, best first. Open Library matches whole
 * words ("ursula le gu" finds nobody), so the last word is sent left open ("gu*"), which also
 * finds the finished word. A last word of one or two letters is too wide to leave open: the
 * words before it are sent and the short one is matched here. The catalog sends the authors
 * with the most books and they're ranked by how much they're read (parseOpenLibraryAuthors).
 * Throws when Open Library doesn't answer.
 */
export async function searchAuthors(query: string, limit = 8): Promise<Author[]> {
  const words = searchWords(query.slice(0, 100));
  if (words.join("").length < MIN_AUTHOR_QUERY) return [];
  const whole = words.join(" ");
  const open = words[words.length - 1].length >= 3;
  if (!open && words.length === 1) return [];
  const ask = (q: string) => openLibraryJson(authorsUrl(q), { timeoutMs: 4000 });
  // If the open-ended form is refused, the words as typed still find a finished name.
  const json = open ? await ask(`${whole}*`).catch(() => ask(whole)) : await ask(words.slice(0, -1).join(" "));
  return parseOpenLibraryAuthors(json, query, limit);
}

/**
 * What the catalog knows about one author: by its id when the caller has one, otherwise the
 * best-known author of exactly that name. Null when the catalog has nobody (or isn't answering).
 */
export async function findAuthor(name: string, openLibraryKey?: string | null): Promise<Author | null> {
  try {
    const found = await searchAuthors(name, 25);
    if (isOpenLibraryAuthorKey(openLibraryKey)) {
      const exact = found.find((a) => a.openLibraryKey === openLibraryKey);
      if (exact) return exact;
    }
    const who = authorKey(name);
    return found.find((a) => authorKey(a.name) === who) ?? null;
  } catch (error) {
    console.warn("Author lookup failed", error);
    return null;
  }
}
