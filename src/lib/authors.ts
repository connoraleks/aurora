import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { AUTHOR_WORK_FIELDS, authorBio, friendsLine, parseAuthorWorks, type AuthorBook, type FriendRead } from "@/domain/author-catalog";
import { authorKey, authorPortraitUrl, isOpenLibraryAuthorKey, parseOpenLibraryAuthors, type Author } from "@/domain/author-search";
import { tagKnownBooks } from "@/domain/book-search";
import { isoLanguage } from "@/domain/covers";
import { FAVORITES_MAX, FAVORITE_NAME_MAX, cleanNames } from "@/domain/profile-showcase";
import { searchWords } from "@/domain/search";
import { knownBooks } from "@/lib/book-search";
import { seriesOfTitles } from "@/lib/book-series";
import { openLibraryJson } from "@/lib/open-library";
import { PERSON } from "@/lib/reads";
import { wearLibraryCovers } from "@/lib/suggested-covers";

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

/**
 * Portraits for favorite authors, by the name asked for: null for an author the catalog has no
 * photo of. An author it didn't answer about is left out, so nobody remembers "no photo" for one.
 */
export async function authorPortraits(names: readonly string[]): Promise<Record<string, string | null>> {
  const found = await Promise.all(
    names.slice(0, FAVORITES_MAX).map(async (name): Promise<[string, string | null] | null> => {
      try {
        const who = authorKey(name);
        const key = (await searchAuthors(name, 25)).find((a) => authorKey(a.name) === who)?.openLibraryKey;
        return [name, key ? authorPortraitUrl(await openLibraryJson(`https://openlibrary.org/authors/${key}.json`, { timeoutMs: 4000 })) : null];
      } catch (error) {
        console.warn("Author portrait failed", error);
        return null;
      }
    }),
  );
  return Object.fromEntries(found.filter((f) => f !== null));
}

/** The author's bio as Open Library has it, or null (none, or no answer). */
export async function bioOf(openLibraryKey: string | null | undefined): Promise<string | null> {
  if (!isOpenLibraryAuthorKey(openLibraryKey)) return null;
  try {
    const json = (await openLibraryJson(`https://openlibrary.org/authors/${openLibraryKey}.json`, { timeoutMs: 4000 })) as { bio?: unknown } | null;
    return authorBio(json?.bio);
  } catch (error) {
    console.warn("Author bio failed", error);
    return null;
  }
}

/** Open Library is asked for an author's books in this many parts at once, each of `PART` books. */
const PARTS = 4;
const PART = 25;

/**
 * An author's most-read works, as Open Library's search sends them. Its answer takes about a
 * twentieth of a second for each work (it looks up the edition in the reader's language), so a
 * hundred in one question took six seconds, or ran out of time. In parts the wait is one part's.
 * Throws when the first part has no answer; a later one that has none is left out, and asked
 * for again on the next visit because only answers are kept.
 */
async function authorWorks(params: Record<string, string>): Promise<{ docs: unknown[] }> {
  const parts = await Promise.allSettled(
    Array.from({ length: PARTS }, (_, i) =>
      openLibraryJson(`https://openlibrary.org/search.json?${new URLSearchParams({ ...params, limit: String(PART), offset: String(i * PART) })}`),
    ),
  );
  if (parts[0].status === "rejected") throw parts[0].reason;
  const docs = parts.flatMap((part) => {
    if (part.status === "rejected") {
      console.warn("Some of an author's books didn't arrive", part.reason);
      return [];
    }
    const found = (part.value as { docs?: unknown } | null)?.docs;
    return Array.isArray(found) ? (found as unknown[]) : [];
  });
  return { docs };
}

/**
 * An author's books for their page, most read first, in the reader's language. With the
 * catalog's id for the author the list is exactly theirs; by name alone, books where they are a
 * minor name are left out. Books with a cover come first. Throws when Open Library doesn't answer.
 */
export async function worksByAuthor(name: string, openLibraryKey: string | null, { limit = 40, lang = "eng" } = {}): Promise<AuthorBook[]> {
  const byKey = isOpenLibraryAuthorKey(openLibraryKey);
  const found = await authorWorks({
    q: byKey ? `author_key:${openLibraryKey}` : `author:"${name.replace(/"/g, "")}"`,
    fields: AUTHOR_WORK_FIELDS,
    sort: "readinglog",
    lang: isoLanguage(lang),
  });
  const works = parseAuthorWorks(found, lang);
  const who = authorKey(name);
  const theirs = works.filter((c) => c.authors.length <= 3 && (byKey || c.authors.slice(0, 2).some((a) => authorKey(a) === who)));
  return [...theirs.filter((c) => c.coverUrl), ...theirs.filter((c) => !c.coverUrl)].slice(0, limit);
}

/**
 * The books with what Book Worms knows about each: whether it's in your library (and which
 * book your copy is), who you know has it, and its series. A series comes from our own catalog
 * first, so it has the name your Library shows, then Open Library, then Hardcover. Each wears
 * the cover it would have in your library. `seriesWaitMs` is how long to wait for Hardcover.
 */
export async function withWhatWeKnow(
  supabase: SupabaseClient,
  userId: string,
  author: string,
  books: AuthorBook[],
  lang = "eng",
  { seriesWaitMs }: { seriesWaitMs?: number } = {},
): Promise<AuthorBook[]> {
  const ids = books.map((b) => b.openLibraryId).filter((id): id is string => !!id);
  const [first, rest, ours, asked] = await Promise.all([
    // A lookup takes 50 books.
    knownBooks(supabase, userId, books.slice(0, 50)),
    knownBooks(supabase, userId, books.slice(50, 100)),
    supabase.from("books").select("open_library_id, series_name, series_position").in("open_library_id", ids).not("series_name", "is", null),
    seriesOfTitles(author, books.filter((b) => !b.seriesName).map((b) => b.title), seriesWaitMs),
    // In place: the cover each one has, or would have, in a library.
    wearLibraryCovers(supabase, books, lang),
  ]);
  const known = new Map([...first, ...rest]);
  const series = new Map((ours.data ?? []).map((b) => [b.open_library_id as string, b]));
  return tagKnownBooks(books, known).map((b, i) => {
    const row = b.openLibraryId ? series.get(b.openLibraryId) : undefined;
    const { seriesName, seriesPosition } = books[i];
    const found = row
      ? { name: row.series_name as string, position: row.series_position == null ? null : Number(row.series_position) }
      : seriesName
        ? { name: seriesName, position: seriesPosition ?? null }
        : asked[b.title];
    const mine = [b.openLibraryId && `ol:${b.openLibraryId}`, b.isbn13 && `isbn:${b.isbn13}`].flatMap((k) => (k ? [known.get(k)?.bookId] : [])).find(Boolean);
    return { ...b, seriesName: found?.name ?? null, seriesPosition: found?.position ?? null, bookId: mine ?? null };
  });
}

export interface AuthorFriends {
  /** Up to four faces. */
  people: { id: string; username: string; display_name: string; avatar_url: string | null }[];
  /** "3 friends read Stephen King. They rate Misery highest." */
  line: string;
}

/**
 * Your friends who finished a book by this author, from the shelves you may see (the select rule
 * on user_books leaves out private books and shelves that aren't shared with you). Null for nobody.
 */
export async function friendsOfAuthor(supabase: SupabaseClient, userId: string, name: string, spellings: readonly string[]): Promise<AuthorFriends | null> {
  const { data: ties } = await supabase.from("friendships").select("requester_id, addressee_id").eq("status", "accepted").limit(500);
  const friends = (ties ?? []).map((t) => (t.requester_id === userId ? t.addressee_id : t.requester_id) as string);
  if (!friends.length) return null;
  const names = [...new Set([name, ...spellings])].map((n) => `"${n.replace(/["\\]/g, "")}"`);
  const { data } = await supabase
    .from("user_books")
    .select(`user_id, book_id, rating, book:books!inner(title, authors), user:profiles!user_books_user_id_fkey(${PERSON})`)
    .in("user_id", friends)
    .eq("status", "finished")
    .filter("book.authors", "ov", `{${names.join(",")}}`)
    .limit(500);
  const rows = (data ?? []) as unknown as { user_id: string; book_id: string; rating: number | null; book: { title: string }; user: AuthorFriends["people"][number] }[];
  const people = new Map(rows.map((r) => [r.user_id, r.user]));
  const reads: FriendRead[] = rows.map((r) => ({ friendId: r.user_id, bookId: r.book_id, title: r.book.title, rating: r.rating }));
  const line = friendsLine(name, reads, (id) => people.get(id)?.display_name ?? "A friend");
  return line ? { people: [...people.values()].slice(0, 4), line } : null;
}

/** Whether this author is one of your favorites (the ones on your profile). */
export async function isFavoriteAuthor(supabase: SupabaseClient, userId: string, name: string): Promise<boolean> {
  const who = authorKey(name);
  return (await favoriteAuthors(supabase, userId)).some((a) => authorKey(a) === who);
}

async function favoriteAuthors(supabase: SupabaseClient, userId: string): Promise<string[]> {
  const { data, error } = await supabase.from("profile_pages").select("favorite_authors").eq("user_id", userId).maybeSingle();
  if (error) throw error;
  return (data?.favorite_authors as string[] | null) ?? [];
}

/** Adds an author to the favorites on your profile, or takes them off. Answers with what's true now, or why not. */
export async function setFavoriteAuthor(supabase: SupabaseClient, userId: string, name: string, favorite: boolean): Promise<{ favorite: boolean } | { error: string }> {
  const who = authorKey(name);
  if (!who || name.trim().length > FAVORITE_NAME_MAX) return { error: "This author can't be a favorite." };
  try {
    const now = await favoriteAuthors(supabase, userId);
    const has = now.some((a) => authorKey(a) === who);
    if (has === favorite) return { favorite };
    if (favorite && now.length >= FAVORITES_MAX) {
      return { error: `You have ${FAVORITES_MAX} favorite authors already. Take one off with Customize on your profile.` };
    }
    const next = favorite ? cleanNames([...now, name]) : now.filter((a) => authorKey(a) !== who);
    const { error } = await supabase.from("profile_pages").upsert({ user_id: userId, favorite_authors: next }, { onConflict: "user_id" });
    if (error) throw error;
    return { favorite };
  } catch (error) {
    console.warn("Saving a favorite author failed", error);
    return { error: "Couldn't save that. Try again." };
  }
}
