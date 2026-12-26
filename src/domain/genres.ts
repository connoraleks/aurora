/**
 * A small, fixed genre list. Open Library's subjects are free text ("Fiction, fantasy,
 * epic", "nyt:hardcover-fiction=2019-05-12", "Large type books"), so we map them onto these
 * slugs before saving them on a book. The same slugs are allowed by the database
 * (app.genre_slugs in 20261218000100_discovery.sql): keep the two lists in step.
 */

export interface Genre {
  slug: string;
  label: string;
  /** The Open Library subject to search when suggesting more of this genre. */
  subject: string;
  /** Matched against lower-cased Open Library subjects. */
  match: RegExp;
  /**
   * For a genre that says what form a book takes, not what it is about. Open Library keeps
   * one list of subjects for every edition of a book, so a novel also collects its comic's
   * and its stage version's ("Comic books, strips" on The Hobbit, "Drama" on Moby Dick). Such
   * a genre counts only when the list says it often and early enough (measured on 250 books,
   * 2026-12-26):
   */
  form?: {
    /** at least this share of the subjects say so, */
    share: number;
    /** and the first of them is among this many from the top (adaptations are listed late). */
    within?: number;
  };
}

export const GENRES: readonly Genre[] = [
  { slug: "fantasy", label: "Fantasy", subject: "fantasy", match: /\bfantasy\b|\bmagic\b|\bdragons?\b|\bwizards?\b/ },
  {
    slug: "science-fiction",
    label: "Science fiction",
    subject: "science fiction",
    match: /science fiction|\bsci-?fi\b|space opera|\bcyberpunk\b/,
  },
  { slug: "dystopian", label: "Dystopian", subject: "dystopias", match: /\bdystopi/ },
  { slug: "romance", label: "Romance", subject: "romance", match: /\bromance\b|love stories/ },
  { slug: "mystery", label: "Mystery", subject: "mystery and detective stories", match: /\bmyster(y|ies)\b|detective/ },
  { slug: "thriller", label: "Thriller", subject: "thrillers", match: /\bthriller|suspense/ },
  { slug: "horror", label: "Horror", subject: "horror", match: /\bhorror\b|ghost stories|\bvampires?\b/ },
  {
    slug: "historical-fiction",
    label: "Historical fiction",
    subject: "historical fiction",
    match: /historical fiction|fiction, historical/,
  },
  {
    slug: "literary-fiction",
    label: "Literary fiction",
    subject: "literary fiction",
    match: /literary fiction|fiction, literary|psychological fiction/,
  },
  { slug: "classics", label: "Classics", subject: "classic literature", match: /\bclassics?\b|classic literature/ },
  { slug: "adventure", label: "Adventure", subject: "adventure stories", match: /adventure/ },
  {
    slug: "young-adult",
    label: "Young adult",
    subject: "young adult fiction",
    match: /young adult|juvenile fiction|\bteens?\b/,
  },
  {
    slug: "children",
    label: "Children's",
    subject: "children's fiction",
    match: /children's (fiction|stories|literature)|picture books/,
  },
  {
    slug: "graphic-novels",
    label: "Graphic novels",
    subject: "graphic novels",
    match: /graphic novels?|comic books|\bcomics\b|\bmanga\b/,
    form: { share: 0.05, within: 14 },
  },
  { slug: "short-stories", label: "Short stories", subject: "short stories", match: /short stories/ },
  { slug: "poetry", label: "Poetry", subject: "poetry", match: /\bpoetry\b|\bpoems\b/ },
  { slug: "humor", label: "Humor", subject: "humor", match: /\bhumou?r\b|\bcomedy\b|humorous/ },
  { slug: "biography", label: "Biography", subject: "biography", match: /\bbiograph/ },
  { slug: "memoir", label: "Memoir", subject: "memoirs", match: /\bmemoirs?\b|autobiograph/ },
  {
    slug: "history",
    label: "History",
    subject: "history",
    match: /^history\b|\bhistory, |world history|military history/,
  },
  {
    slug: "true-crime",
    label: "True crime",
    subject: "true crime",
    match: /true crime|criminals|murder.*case studies/,
  },
  {
    slug: "science",
    label: "Science",
    subject: "popular science",
    match: /popular science|\bphysics\b|\bbiology\b|\bastronomy\b|\bevolution\b/,
  },
  { slug: "psychology", label: "Psychology", subject: "psychology", match: /\bpsychology\b/ },
  { slug: "philosophy", label: "Philosophy", subject: "philosophy", match: /\bphilosophy\b/ },
  {
    slug: "self-help",
    label: "Self-help",
    subject: "self-help",
    match: /self-help|self-actualization|personal growth/,
  },
  {
    slug: "business",
    label: "Business",
    subject: "business",
    // Not "Business intelligence", which is corporate spying (Neuromancer).
    match: /\bbusiness\b(?! intelligence)|\bmanagement\b|\beconomics\b|entrepreneur/,
  },
  { slug: "politics", label: "Politics", subject: "politics", match: /\bpolitic/ },
  { slug: "religion", label: "Religion", subject: "religion", match: /\breligio|spiritual|christian life/ },
  { slug: "nature", label: "Nature", subject: "nature", match: /\bnature\b|natural history|\bclimate\b|environment/ },
  {
    slug: "travel",
    label: "Travel",
    subject: "travel",
    // Not "Time travel", "Space travel" or "Travel, fiction".
    match: /^travel\b(?!.*fiction)|description and travel|travel writ/,
  },
  { slug: "cooking", label: "Cooking", subject: "cooking", match: /\bcook(ing|ery)\b|recipes/ },
  { slug: "plays", label: "Plays", subject: "drama", match: /\bdramas?\b|\bplays\b/, form: { share: 0.08 } },
];

const BY_SLUG = new Map(GENRES.map((g) => [g.slug, g]));

/** The slugs for genres named as people do on their profile ("Science fiction"); ones we don't suggest by are left out. */
export function slugsForGenres(names: readonly string[]): string[] {
  const wanted = new Set(names.map((n) => n.trim().toLowerCase()));
  return GENRES.filter((g) => wanted.has(g.label.toLowerCase())).map((g) => g.slug);
}

export const genre = (slug: string): Genre | undefined => BY_SLUG.get(slug);

// Subjects that never say anything about the book itself.
const NOISE =
  /^nyt:|bestseller|large type|accessible book|protected daisy|in library|lending library|open library|^fiction$|^fiction, general$|^english language|translations into/;

/**
 * Open Library subjects to genre slugs, most-mentioned first, at most `max`.
 * "Fiction, fantasy, epic" and "Dragons" both vote for fantasy. Give it the whole list in Open
 * Library's order: a genre with a `form` depends on both.
 */
export function genresFromSubjects(subjects: unknown, max = 4): string[] {
  if (!Array.isArray(subjects)) return [];
  const votes = new Map<string, number>();
  const firstAt = new Map<string, number>();
  const list = subjects.slice(0, 80);
  for (const [at, raw] of list.entries()) {
    if (typeof raw !== "string") continue;
    const s = raw.toLowerCase().trim();
    if (!s || NOISE.test(s)) continue;
    for (const g of GENRES) {
      if (!g.match.test(s)) continue;
      votes.set(g.slug, (votes.get(g.slug) ?? 0) + 1);
      if (!firstAt.has(g.slug)) firstAt.set(g.slug, at);
    }
  }
  for (const { slug, form } of GENRES) {
    if (!form || !votes.has(slug)) continue;
    const enough = votes.get(slug)! / list.length >= form.share;
    const early = form.within === undefined || firstAt.get(slug)! < form.within;
    if (!enough || !early) votes.delete(slug);
  }
  // Stable: ties keep the list's order, which puts fiction genres before broad ones.
  const order = new Map(GENRES.map((g, i) => [g.slug, i]));
  return [...votes.entries()]
    .sort((a, b) => b[1] - a[1] || order.get(a[0])! - order.get(b[0])!)
    .slice(0, max)
    .map(([slug]) => slug);
}

/** The genre comics shelve under when nothing says otherwise. */
export const COMICS_GENRE = "graphic-novels";

/**
 * The one genre a copy shelves under in "Group by Genre": the reader's own pick for their
 * copy, else the catalog's best fit, else Graphic novels for a comic. Null = none known yet.
 */
export function genreOf(entry: {
  genre?: string | null;
  book: { subjects?: readonly string[] | null; comic_kind?: string | null };
}): string | null {
  if (entry.genre && BY_SLUG.has(entry.genre)) return entry.genre;
  const fromCatalog = entry.book.subjects?.find((slug) => BY_SLUG.has(slug));
  if (fromCatalog) return fromCatalog;
  return entry.book.comic_kind ? COMICS_GENRE : null;
}

/** The genre's place in the list, for ordering shelves that tie. */
export const genreRank = (slug: string): number => {
  const i = GENRES.findIndex((g) => g.slug === slug);
  return i < 0 ? GENRES.length : i;
};

/**
 * Open Library searches that find a book's subjects, best first: its work when we know it,
 * else its ISBN, then its title and first author.
 */
export function genreLookupQueries(book: {
  title: string;
  authors: readonly string[];
  isbn13?: string | null;
  open_library_id?: string | null;
}): string[] {
  if (book.open_library_id && /^OL\d+W$/.test(book.open_library_id)) return [`key:/works/${book.open_library_id}`];
  const quoted = (s: string) => `"${s.replace(/["\\]/g, " ").trim()}"`;
  const author = book.authors[0]?.trim();
  const byTitle = `title:${quoted(book.title)}${author ? ` author:${quoted(author)}` : ""}`;
  return book.isbn13 && /^\d{13}$/.test(book.isbn13) ? [`isbn:${book.isbn13}`, byTitle] : [byTitle];
}

/** A book the catalog was never asked about: "Group by Genre" looks its genre up. */
export function needsGenreLookup(book: { subjects?: readonly string[] | null; subjects_checked_at?: string | null; comic_kind?: string | null }): boolean {
  return !book.comic_kind && !book.subjects_checked_at && !(book.subjects?.length);
}
