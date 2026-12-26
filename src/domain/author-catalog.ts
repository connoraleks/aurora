/**
 * What the catalog (Open Library) knows about one author, tidied for their page: their books in
 * the reader's language, without box sets, coloring books and half-books, each with its place in
 * a series, and a short bio. Read by the server only; the page itself, on both apps, is
 * src/domain/author-page.ts.
 */
import { parseOpenLibrary, type BookCandidate } from "./book-search";
import { searchResultEdition } from "./covers";
import { genresFromSubjects } from "./genres";
import { isOddEdition, seriesKey } from "./discovery";
import { bookKey, searchWords } from "./search";

/** A book on an author's page: a search result, plus its series and your own copy of it. */
export interface AuthorBook extends BookCandidate {
  /** Your copy, when it's in your library (`shelf` says where). */
  bookId?: string | null;
  seriesName?: string | null;
  seriesPosition?: number | null;
}

/** The search fields an author's page needs: the title in the reader's language, and the series. */
export const AUTHOR_WORK_FIELDS =
  "key,title,subtitle,author_name,first_publish_year,isbn,cover_i,number_of_pages_median,subject,series_name,series_position," +
  "editions,editions.key,editions.title,editions.cover_i,editions.language,editions.isbn,editions.publisher";

// Words every other English title has and titles in other languages don't.
const ENGLISH = new Set(["the", "of", "and", "in", "to", "for", "on", "at", "with", "from", "by", "my", "is", "who", "when", "s"]);
const englishWords = (title: string) => title.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter((w) => ENGLISH.has(w)).length;
/** Letters English titles don't use: another script, or accents. */
const foreignLetters = (title: string) => /[^\p{Script=Latin}\p{N}\p{P}\p{S}\p{Z}\p{M}]/u.test(title) || /[ąćęłńśźżščřžůěőűğışãõñß¿¡]/i.test(title);

/**
 * The title to list a work under. The catalog files works under their first title in any
 * language ("A Torre Negra") and offers an edition in the reader's ("The Waste Lands"), but that
 * edition is often named after the series or cut short ("The Dark Tower" for The Gunslinger), so
 * an English work keeps its own title unless the edition's reads as English and its own doesn't.
 */
export function workTitle(own: string, edition: string | null, lang: string): string {
  if (!edition || bookKey(own) === bookKey(edition)) return own;
  if (lang !== "eng") return edition;
  if (foreignLetters(own) && !foreignLetters(edition)) return edition;
  return englishWords(edition) > 0 && englishWords(own) === 0 && !within(own, edition) ? edition : own;
}

/** One title is the other with words around it: "Danse Macabre", "Stephen King's Danse Macabre". */
function within(a: string, b: string): boolean {
  const [x, y] = [searchWords(a).join(" "), searchWords(b).join(" ")].map((t) => ` ${t} `);
  return x.includes(y) || y.includes(x);
}

// Half a book sold on its own, and things to color in.
const PART = /(?:[,:(–-]|\s)\s*part\s+(?:one|two|three|four|\d+)(?:\s+of\s+\w+)?\)?\s*$/i;
const NOT_A_BOOK = /\bcolou?ring book\b|\bcalendar\b|\bjournal\b.*\bblank\b/i;
/** Several books under one title, as the catalog names its editions: "Throne of Glass 1-3 set". */
const SET = /\b(collection|\d+[\s-]?books?|set)\s*$|\bcollection set\b/i;

/** The series a work says it's in: "3" of "The Dark Tower". A range ("1-4") is a box set. */
function seriesOfWork(doc: Record<string, unknown>): { name: string | null; position: number | null; range: boolean } {
  const names = Array.isArray(doc.series_name) ? doc.series_name : [];
  const places = Array.isArray(doc.series_position) ? doc.series_position : [];
  const found = names.flatMap((n, i) => {
    const name = typeof n === "string" ? n.trim().slice(0, 300) : "";
    const place = String(places[i] ?? "").trim();
    return name && seriesKey(name) ? [{ name, place }] : [];
  });
  const numbered = found.find((s) => /^\d{1,3}(\.\d{1,2})?$/.test(s.place) && Number(s.place) > 0);
  if (numbered) return { name: numbered.name, position: Number(numbered.place), range: false };
  return { name: found[0]?.name ?? null, position: null, range: found.some((s) => /\d\s*[-–,&]\s*\d/.test(s.place)) };
}

/**
 * An author's works from Open Library's search (/search.json, most read first) as books to show,
 * in the same order. One title is listed once: the catalog often has a book as several works.
 * Works that only exist in other languages go, unless that would leave nothing.
 */
export function parseAuthorWorks(json: unknown, lang = "eng"): AuthorBook[] {
  const docs = (json as { docs?: unknown } | null)?.docs;
  if (!Array.isArray(docs)) return [];
  const seen = new Set<string>();
  const kept: { book: AuthorBook; readable: boolean }[] = [];
  for (const raw of docs) {
    const doc = raw as Record<string, unknown>;
    const [candidate] = parseOpenLibrary({ docs: [doc] }, lang);
    if (!candidate?.openLibraryId || !/^OL\d+W$/.test(candidate.openLibraryId)) continue;
    const own = String(doc.title).replace(/\s+/g, " ").trim().slice(0, 500);
    const edition = searchResultEdition(doc, lang).title;
    const title = workTitle(own, edition, lang);
    const series = seriesOfWork(doc);
    if (series.range || NOT_A_BOOK.test(title) || PART.test(own) || SET.test(title)) continue;
    // A work called "Mistborn" whose editions are all "Mistborn Trilogy". The New York Trilogy is a book.
    if (!series.name && edition && title !== edition && (SET.test(edition) || /\btrilogy\s*$/i.test(edition))) continue;
    if (isOddEdition(own, candidate.subtitle, genresFromSubjects(doc.subject)) || isOddEdition(title, null, [])) continue;
    const key = bookKey(title);
    if (seen.has(key)) continue;
    seen.add(key);
    kept.push({ book: { ...candidate, title, seriesName: series.name, seriesPosition: series.position }, readable: inLanguage(doc, lang) });
  }
  const readable = kept.filter((k) => k.readable);
  return (readable.length ? readable : kept).map((k) => k.book);
}

/** False when the best edition the catalog has for this reader is in another language. */
function inLanguage(doc: Record<string, unknown>, lang: string): boolean {
  const edition = (doc.editions as { docs?: { language?: unknown }[] } | undefined)?.docs?.[0];
  const languages = Array.isArray(edition?.language) ? edition.language : [];
  return languages.length === 0 || languages.includes(lang) || languages.includes("und") || languages.includes("mul");
}

const BIO_MAX = 700;

/**
 * An author's bio as plain text: the first paragraphs of what Open Library has, without its
 * links, emphasis and "Source:" lines, cut at the end of a sentence. Null when there's nothing
 * worth showing.
 */
export function authorBio(raw: unknown): string | null {
  const value = typeof raw === "string" ? raw : (raw as { value?: unknown } | null)?.value;
  if (typeof value !== "string") return null;
  const text = value
    .replace(/\r\n?/g, "\n")
    .replace(/<[^>]{1,200}>/g, "")
    // [Mistborn][3], [Wikipedia](https://…), and the list of addresses at the end.
    .replace(/^\s*\[[^\]]{1,40}\]:\s*\S+.*$/gm, "")
    .replace(/\(\s*\[[^\]]{1,80}\]\s*(?:\[[^\]]{0,40}\]|\([^)]*\))\s*\)/g, "")
    .replace(/\[([^\]]{1,200})\]\s?(?:\[[^\]]{0,40}\]|\([^)\s]*\))/g, "$1")
    .replace(/[*_]{1,3}(\S(?:[^*_\n]*\S)?)[*_]{1,3}/g, "$1")
    .replace(/^\s*(source|from|via|see also|references?)\s*:?.{0,120}$/gim, "")
    .replace(/https?:\/\/\S+/g, "")
    .split(/\n\s*\n/)
    .map((p) => p.replace(/\s+/g, " ").trim())
    .filter((p) => p.length > 1 && !/^[-=#*_\s]+$/.test(p))
    .join("\n\n");
  if (text.length < 30) return null;
  if (text.length <= BIO_MAX) return text;
  const cut = text.slice(0, BIO_MAX);
  const end = Math.max(...[...cut.matchAll(/[.!?]["”’)]?(?=\s)/g)].map((m) => m.index + m[0].length), 0);
  return end > 120 ? cut.slice(0, end).trim() : `${cut.slice(0, cut.lastIndexOf(" ")).trim()}…`;
}

/** Someone you know who finished one of the author's books. `rating` is 1 to 10, in half stars. */
export interface FriendRead {
  friendId: string;
  bookId: string;
  title: string;
  rating: number | null;
}

/**
 * "3 friends read Stephen King. They rate Misery highest.", or "Maya read Stephen King and rates
 * Misery highest." with one. The best book is the one with the highest average, and with a tie
 * the one more of them rated; under 3½ stars nothing is called their highest. Null for nobody.
 */
export function friendsLine(author: string, reads: readonly FriendRead[], nameOf: (id: string) => string): string | null {
  const friends = [...new Set(reads.map((r) => r.friendId))];
  if (friends.length === 0) return null;
  const books = new Map<string, { title: string; ratings: number[] }>();
  for (const r of reads) {
    if (r.rating == null) continue;
    const book = books.get(r.bookId) ?? { title: r.title, ratings: [] };
    book.ratings.push(r.rating);
    books.set(r.bookId, book);
  }
  const best = [...books.values()]
    .map((b) => ({ ...b, average: b.ratings.reduce((a, n) => a + n, 0) / b.ratings.length }))
    .filter((b) => b.average >= 7)
    .sort((a, b) => b.average - a.average || b.ratings.length - a.ratings.length || (a.title < b.title ? -1 : 1))[0];
  if (friends.length === 1) return `${nameOf(friends[0])} read ${author}${best ? ` and rates ${best.title} highest` : ""}.`;
  return `${friends.length} friends read ${author}.${best ? ` They rate ${best.title} highest.` : ""}`;
}
