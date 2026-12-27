import { authorKey } from "./author-search";
import {
  keysFor,
  seriesHint,
  seriesKey,
  skipsAhead,
  socialLine,
  stars,
  type Suggestion,
  type SuggestionRow,
} from "./discovery";
import { genre } from "./genres";
import { closestSeed, genreConflict, shortTitle, similarReason, type SubjectProfile } from "./similar";

/**
 * A club's Wishlists page, below the overlaps: books on the others' lists that suit the reader,
 * each with its reason, then everything each member wants to read. Pure, so the wording and the
 * picking are tested without a database; src/lib/club-wishlists.ts loads what it needs. Both
 * apps show what comes out of here (the iPhone through /api/v1/clubs/<id>/wishlists).
 */

/** One book somebody else in the club wants to read (public.club_wishlist_books). */
export interface ClubWish {
  key: string;
  bookId: string;
  title: string;
  authors: string[];
  coverUrl: string | null;
  pages: number | null;
  isbn13: string | null;
  openLibraryId: string | null;
  genres: string[];
  series: { name: string; position: number } | null;
  /** Member ids, the reader's own among them when it's on their list too. */
  wantedBy: string[];
  inClub: boolean;
  nominated: boolean;
}

export interface ClubMember {
  id: string;
  name: string;
}

/** A book on the reader's own shelf, as far as a reason needs it. */
export interface ShelfBook {
  title: string;
  authors: string[];
  openLibraryId: string | null;
  status: string;
  /** 1-10, half stars. */
  rating: number | null;
}

/** A book the reader loves, with what it's about. */
export interface LovedBook {
  title: string;
  profile: SubjectProfile;
}

/** What a reason can be drawn from. */
export interface WishReader {
  shelf: ShelfBook[];
  favoriteAuthors: string[];
  loved: LovedBook[];
  /** seriesKey -> the furthest book they've read or started. */
  seriesProgress: Map<string, number>;
  /** Lower-cased authors they said "Not this author" to. */
  mutedAuthors: Set<string>;
}

/** Most books in "You might like these". */
const MIGHT_LIKE = 10;
/** Two broad genres in common says little, so those only fill the row up to this many. */
const ENOUGH = 4;
/** Two books by one author are plenty in a row that short. */
const PER_AUTHOR = 2;

interface Fit {
  reason: string;
  /** Higher first. Under `BROAD_FIT` it only fills up a short row. */
  score: number;
}

const BROAD_FIT = 40;

const first = (name: string) => name.trim().split(/\s+/)[0] || name;

/** What the reader makes of an author, from their shelf. Null: they've turned them down. */
function authorFit(wish: ClubWish, reader: WishReader): Fit | "never" | null {
  for (const author of wish.authors.slice(0, 2)) {
    const key = authorKey(author);
    if (!key) continue;
    if (reader.mutedAuthors.has(author.toLowerCase().trim())) return "never";
    const books = reader.shelf.filter((b) => b.authors.some((a) => authorKey(a) === key));
    const best = Math.max(0, ...books.map((b) => b.rating ?? 0));
    const gaveUp = books.length > 0 && books.every((b) => b.status === "did_not_finish");
    if (gaveUp || (best > 0 && best <= 4)) return "never";

    const by = `By ${author}`;
    const loved = best >= 8 ? books.find((b) => b.rating === best) : undefined;
    if (loved) return { reason: `${by}. You gave ${shortTitle(loved.title)} ${stars(best)}`, score: 80 + best };
    if (reader.favoriteAuthors.some((a) => authorKey(a) === key))
      return { reason: `${by}, one of your favorite authors`, score: 87 };
    const read = books.find((b) => b.status === "finished");
    if (read) return { reason: `${by}. You've read ${shortTitle(read.title)}`, score: 80 };
    const reading = books.find((b) => b.status === "reading");
    if (reading) return { reason: `${by}. You're reading ${shortTitle(reading.title)}`, score: 78 };
    const wanted = books.find((b) => b.status === "want_to_read");
    if (wanted) return { reason: `${by}. You want to read ${shortTitle(wanted.title)} too`, score: 60 };
  }
  return null;
}

/** The series a wish belongs to: the catalog's, else what its title says. */
const seriesOf = (wish: ClubWish) => wish.series ?? seriesHint(wish.title);

/**
 * Why this book would suit the reader, or null when nothing they've read says so: the next in a
 * series they're in, an author they know, what it shares with a book they loved.
 */
export function wishFit(wish: ClubWish, reader: WishReader, subjects: SubjectProfile | undefined): Fit | null {
  const author = authorFit(wish, reader);
  if (author === "never") return null;
  const series = seriesOf(wish);
  if (series?.name && series.position > 1) {
    const reached = reader.seriesProgress.get(seriesKey(series.name));
    if (reached !== undefined && Math.floor(series.position) === Math.floor(reached) + 1)
      return { reason: `Book ${series.position} of ${series.name}, next for you`, score: 100 };
  }
  // Book 3 before book 2 is a spoiler, not a suggestion.
  if (skipsAhead(series, reader.seriesProgress)) return null;
  if (author) return author;

  const genres = subjects?.genres.length ? subjects.genres : wish.genres;
  const alike = reader.loved.filter((b) => !genreConflict(b.profile.genres, genres));
  const near = closestSeed(subjects?.specific ?? [], alike);
  if (near && near.shared.length >= 2)
    return { reason: similarReason(near.shared, near.seed.title), score: 50 + Math.min(near.shared.length, 9) };
  let broad: Fit | null = null;
  for (const b of alike) {
    const shared = genres.filter((g) => b.profile.genres.includes(g)).map((g) => genre(g)?.label.toLowerCase() ?? g);
    if (shared.length >= 2 && (!broad || shared.length > broad.score))
      broad = { reason: similarReason(shared, b.title), score: shared.length };
  }
  return broad;
}

/** What the club is already doing with a wish, for the small print on its card. */
const clubNote = (wish: ClubWish) =>
  wish.inClub ? "Already a club book" : wish.nominated ? "Nominated for the next book" : null;

const line = (...parts: (string | null)[]) => parts.filter(Boolean).join(" · ") || null;

const card = (wish: ClubWish, reason: string, social: string | null): Suggestion => ({
  key: wish.key,
  bookId: wish.bookId,
  candidate: {
    title: wish.title,
    subtitle: null,
    authors: wish.authors,
    coverUrl: wish.coverUrl,
    publishedYear: null,
    pageCount: wish.pages,
    isbn13: wish.isbn13,
    openLibraryId: wish.openLibraryId,
    googleBooksId: null,
  },
  reason,
  people: [],
  rating: null,
  pages: wish.pages,
  moods: [],
  genres: wish.genres,
  social,
});

const wishKeys = (w: ClubWish) => [w.key, ...keysFor(w.openLibraryId, w.title, w.authors)];

export interface WishRowsInput {
  viewerId: string;
  /** The members who brought a list and are still in the club, in the page's order. */
  sharers: ClubMember[];
  /** Newest first. */
  wishes: ClubWish[];
  reader: WishReader;
  /** Keys of books the reader said "Not for me" to. */
  dismissed: Set<string>;
  /** What each wish is about, by its key; missing when nobody knows. */
  subjects: Map<string, SubjectProfile>;
  /** Tune your picks and the length limit; only the suggestions follow it. */
  suits: (s: Suggestion) => boolean;
}

/** The wishes a reader has yet to meet: nothing on their shelf, nothing they turned down. */
export function freshWishes(wishes: ClubWish[], shelf: ShelfBook[], dismissed: Set<string>): ClubWish[] {
  const mine = new Set(shelf.flatMap((b) => keysFor(b.openLibraryId, b.title, b.authors)));
  return wishes.filter((w) => !wishKeys(w).some((k) => mine.has(k) || dismissed.has(k)));
}

/**
 * "You might like these", then a row for each member with everything on their list the reader
 * doesn't have. A row stands for a whole list, so somebody whose shelf is hidden gets none:
 * their books only show where several people want the same one.
 */
export function wishRows({
  viewerId,
  sharers,
  wishes,
  reader,
  dismissed,
  subjects,
  suits,
}: WishRowsInput): SuggestionRow[] {
  const others = sharers.filter((m) => m.id !== viewerId);
  const firsts = others.map((m) => first(m.name));
  const nameOf = new Map(
    others.map((m, i) => [m.id, firsts.filter((f) => f === firsts[i]).length > 1 ? m.name : firsts[i]]),
  );
  const wantedBy = (w: ClubWish, except?: string) =>
    w.wantedBy.filter((id) => id !== except && nameOf.has(id)).map((id) => ({ display_name: nameOf.get(id)! }));

  const fresh = freshWishes(wishes, reader.shelf, dismissed);
  const fits = new Map(fresh.map((w) => [w.key, wishFit(w, reader, subjects.get(w.key))]));

  const byAuthor = new Map<string, number>();
  const picked = fresh
    .map((w, i) => ({ w, i, fit: fits.get(w.key) }))
    .filter((x): x is typeof x & { fit: Fit } => !!x.fit && !x.w.inClub)
    .sort((a, b) => b.fit.score - a.fit.score || b.w.wantedBy.length - a.w.wantedBy.length || a.i - b.i)
    .map(({ w, fit }) => ({ fit, s: card(w, fit.reason, line(socialLine(wantedBy(w), []), clubNote(w))) }))
    .filter(({ s }) => suits(s))
    .filter(({ s }) => {
      const author = authorKey(s.candidate.authors[0] ?? "");
      const n = (byAuthor.get(author) ?? 0) + 1;
      byAuthor.set(author, n);
      return !author || n <= PER_AUTHOR;
    })
    .filter(({ fit }, i) => fit.score >= BROAD_FIT || i < ENOUGH)
    .slice(0, MIGHT_LIKE)
    .map(({ s }) => s);

  const rows: SuggestionRow[] = [];
  if (picked.length > 0)
    rows.push({
      id: "wishes",
      title: "You might like these",
      note: "From the others' lists, going by what you've read",
      items: picked,
    });

  for (const m of others) {
    const list = wishes.filter((w) => w.wantedBy.includes(m.id));
    // Only books that two others want: nothing here says their own list is open to the reader.
    if (!list.some((w) => wantedBy(w, m.id).length === 0)) continue;
    const items = fresh
      .filter((w) => w.wantedBy.includes(m.id))
      .map((w) => card(w, fits.get(w.key)?.reason ?? "", line(alsoWanted(wantedBy(w, m.id)), clubNote(w))));
    if (items.length === 0) continue;
    const have = list.length - freshWishes(list, reader.shelf, new Set()).length;
    rows.push({
      id: "member",
      title: `${nameOf.get(m.id)} wants to read`,
      note: have > 0 ? `And ${have} already in your library` : null,
      items,
    });
  }
  return rows;
}

/** "Sasha wants it too" */
function alsoWanted(people: { display_name: string }[]): string | null {
  const said = socialLine(people, []);
  return said ? said.replace(/ to read it$/, " it too") : null;
}

/**
 * The line under the rows, when somebody's list isn't there: why, without saying reading
 * is hidden.
 */
export function wishNote(rows: SuggestionRow[], otherSharers: number): string | null {
  if (otherSharers === 0) return null;
  const members = rows.filter((r) => r.id === "member").length;
  if (members >= otherSharers) return null;
  const why = "A list shows here when its owner shares their reading with you and it has books you don't have.";
  return members === 0 && rows.length === 0 ? `Nothing new to you on the other lists yet. ${why}` : why;
}

/**
 * What bringing a list shows of it, by the reader's own "Who can see my reading": a list says no
 * more than their library already does (app.club_wishes in the database holds to this). A book
 * several want names everyone who wants it (WishedBook), so the words say that too.
 */
export function listPrivacy(shelfVisibility: string): string {
  if (shelfVisibility === "only_me")
    return "Your reading is hidden from everyone, so the club only sees your name on books several of you want. The rest of your list stays hidden.";
  if (shelfVisibility === "friends")
    return "Friends in the club see what's on it. Everyone else only sees your name on books several of you want. Private books never show.";
  return "The club sees what's on it, as they can in your library. Private books never show.";
}
