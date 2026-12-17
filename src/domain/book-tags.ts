/**
 * Personal book tags: your own short labels on a copy in your library ("comfort read",
 * "borrowed from Mom", "beach"). They are private, only you see them. A copy holds up to 10
 * tags of up to 24 characters; the same words in other capitals are the same tag. You add
 * and remove them on the book's page, and the Library can show only the books with one tag.
 * Stored in book_tags (the database checks the same rules). The iPhone app mirrors this file
 * (ios/Aurora/Domain/BookTags.swift).
 */

export const TAG_MAX = 24;
export const TAGS_PER_BOOK = 10;

/** A tag as it's stored: one line, commas dropped, runs of spaces made one, trimmed, at most 24 characters. */
export function cleanTag(text: string): string {
  const line = text.replace(/,/g, " ").replace(/\s+/g, " ").trim();
  return Array.from(line).slice(0, TAG_MAX).join("").trimEnd();
}

/** The key two spellings of one tag share ("Beach" and "beach"). */
export function tagKey(tag: string): string {
  return cleanTag(tag).toLowerCase();
}

/** Why a tag can't go on a book, in words to show, or null when it can. `onBook` are the tags it has. */
export function tagProblem(typed: string, onBook: readonly string[]): string | null {
  const tag = cleanTag(typed);
  if (!tag) return "Type a tag first.";
  if (onBook.some((t) => tagKey(t) === tagKey(tag))) return "This book already has that tag.";
  if (onBook.length >= TAGS_PER_BOOK) return `A book can have up to ${TAGS_PER_BOOK} tags.`;
  return null;
}

/** One of your tags, with how many books carry it. */
export interface TagCount {
  tag: string;
  books: number;
}

export interface TagIndex {
  /** Each copy's tags (by user_books id), in the order they were added. */
  byEntry: Record<string, string[]>;
  /** Every tag you use, most used first, then A to Z. */
  all: TagCount[];
}

export const NO_TAGS: TagIndex = { byEntry: {}, all: [] };

/**
 * Your tags, from what my_book_tags() answers ({ copy id: [tags] }). Spellings that differ
 * only in capitals count as one tag, shown the way most books spell it.
 */
export function tagIndex(raw: unknown): TagIndex {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return NO_TAGS;
  const byEntry: Record<string, string[]> = {};
  const counts = new Map<string, Map<string, number>>();
  for (const [entryId, value] of Object.entries(raw as Record<string, unknown>)) {
    if (!Array.isArray(value)) continue;
    const tags = value.filter((t): t is string => typeof t === "string" && cleanTag(t) !== "").map(cleanTag);
    if (tags.length === 0) continue;
    byEntry[entryId] = tags;
    for (const tag of tags) {
      const spellings = counts.get(tagKey(tag)) ?? new Map<string, number>();
      spellings.set(tag, (spellings.get(tag) ?? 0) + 1);
      counts.set(tagKey(tag), spellings);
    }
  }
  const all = [...counts.values()].map((spellings) => {
    const ranked = [...spellings.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
    return { tag: ranked[0][0], books: ranked.reduce((n, [, books]) => n + books, 0) };
  });
  all.sort((a, b) => b.books - a.books || a.tag.localeCompare(b.tag, "en", { sensitivity: "base" }));
  return { byEntry, all };
}

/** The spelling you already use for a tag, so "beach" typed on a second book joins "Beach". */
export function knownSpelling(all: readonly TagCount[], typed: string): string {
  const tag = cleanTag(typed);
  return all.find((t) => tagKey(t.tag) === tagKey(tag))?.tag ?? tag;
}

/** Tags of yours this book doesn't have yet, to add with one tap; narrowed by what's typed. */
export function tagSuggestions(all: readonly TagCount[], onBook: readonly string[], typed = "", limit = 8): string[] {
  const has = new Set(onBook.map(tagKey));
  const start = tagKey(typed);
  return all
    .filter((t) => !has.has(tagKey(t.tag)) && (start === "" || tagKey(t.tag).includes(start)))
    .slice(0, limit)
    .map((t) => t.tag);
}

/** The ?tag= of a Library link: one of your tags (in your spelling), or null. */
export function parseTagParam(value: unknown, all: readonly TagCount[]): string | null {
  if (typeof value !== "string" || !cleanTag(value)) return null;
  return all.find((t) => tagKey(t.tag) === tagKey(value))?.tag ?? null;
}

/** Only the copies that carry the tag (null = every copy). */
export function filterByTag<T extends { id: string }>(entries: readonly T[], index: TagIndex, tag: string | null): T[] {
  if (!tag) return [...entries];
  const key = tagKey(tag);
  return entries.filter((e) => (index.byEntry[e.id] ?? []).some((t) => tagKey(t) === key));
}

/** The Tags row's short answer on a book's page: "comfort read, beach", or an invitation. */
export function tagsLine(tags: readonly string[]): string {
  return tags.length > 0 ? tags.join(", ") : "Add a tag";
}
