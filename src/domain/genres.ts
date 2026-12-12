/**
 * A small, fixed genre list. Open Library's subjects are free text ("Fiction, fantasy,
 * epic", "nyt:hardcover-fiction=2019-05-12", "Large type books"), so we map them onto these
 * slugs before saving them on a book. The same slugs are allowed by the database
 * (app.genre_slugs in 20261217000100_discovery.sql): keep the two lists in step.
 */

export interface Genre {
  slug: string;
  label: string;
  /** The Open Library subject to search when suggesting more of this genre. */
  subject: string;
  /** Matched against lower-cased Open Library subjects. */
  match: RegExp;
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
    match: /\bbusiness\b|\bmanagement\b|\beconomics\b|entrepreneur/,
  },
  { slug: "politics", label: "Politics", subject: "politics", match: /\bpolitic/ },
  { slug: "religion", label: "Religion", subject: "religion", match: /\breligio|spiritual|christian life/ },
  { slug: "nature", label: "Nature", subject: "nature", match: /\bnature\b|natural history|\bclimate\b|environment/ },
  { slug: "travel", label: "Travel", subject: "travel", match: /\btravel\b|description and travel/ },
  { slug: "cooking", label: "Cooking", subject: "cooking", match: /\bcook(ing|ery)\b|recipes/ },
  { slug: "plays", label: "Plays", subject: "drama", match: /^drama\b|\bplays\b/ },
];

const BY_SLUG = new Map(GENRES.map((g) => [g.slug, g]));

export const genre = (slug: string): Genre | undefined => BY_SLUG.get(slug);

// Subjects that never say anything about the book itself.
const NOISE =
  /^nyt:|bestseller|large type|accessible book|protected daisy|in library|lending library|open library|^fiction$|^fiction, general$|^english language|translations into/;

/**
 * Open Library subjects to genre slugs, most-mentioned first, at most `max`.
 * "Fiction, fantasy, epic" and "Dragons" both vote for fantasy.
 */
export function genresFromSubjects(subjects: unknown, max = 4): string[] {
  if (!Array.isArray(subjects)) return [];
  const votes = new Map<string, number>();
  for (const raw of subjects.slice(0, 80)) {
    if (typeof raw !== "string") continue;
    const s = raw.toLowerCase().trim();
    if (!s || NOISE.test(s)) continue;
    for (const g of GENRES) {
      if (g.match.test(s)) votes.set(g.slug, (votes.get(g.slug) ?? 0) + 1);
    }
  }
  // Stable: ties keep the list's order, which puts fiction genres before broad ones.
  const order = new Map(GENRES.map((g, i) => [g.slug, i]));
  return [...votes.entries()]
    .sort((a, b) => b[1] - a[1] || order.get(a[0])! - order.get(b[0])!)
    .slice(0, max)
    .map(([slug]) => slug);
}
