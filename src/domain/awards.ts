/**
 * Book awards: the pure rules. The lists themselves are in src/data/awards/lists.json,
 * read by src/lib/award-lists.ts. The website shows them under Discover, Awards; the iPhone
 * app reads the same from /api/v1/awards.
 */
import { keysFor, matchKey } from "@/domain/discovery";
import { counted } from "@/domain/words";

/** One book that was up for an award. */
export interface AwardEntry {
  title: string;
  authors: string[];
  won: boolean;
  /** Its Open Library work, when there is one. */
  workId: string | null;
}

export interface AwardYear {
  /** As the award itself counts: the 2025 Pulitzer is for books of 2024. */
  year: number;
  /** Winners first. */
  entries: AwardEntry[];
}

/** One award in src/data/awards/lists.json: category, year, then [title, author(s), work]. */
export type AwardFile = Record<string, Record<string, { won: AwardLine[]; up: AwardLine[] }>>;
export type AwardLine = (string | string[] | null)[];

/** One prize an award gives: the Pulitzer gives one for fiction, one for history and so on. */
export interface AwardCategory {
  slug: string;
  name: string;
  /** In a sentence: "Won the Pulitzer Prize for Fiction". */
  prize: string;
  /** Readers of these genres get its books on Discover (src/domain/genres.ts). */
  genres: string[];
}

export const AWARD_GROUPS = ["Fiction and nonfiction", "Science fiction, fantasy and horror", "Mystery", "Young readers", "Comics"] as const;
export type AwardGroup = (typeof AWARD_GROUPS)[number];

export interface Award {
  slug: string;
  name: string;
  /** On a card, where the full name won't fit: "Won the Pulitzer, 2025". */
  short: string;
  group: AwardGroup;
  /** One line on what it is. */
  about: string;
  /** What this award calls a book that was up for it and didn't win. */
  runnerUp: { label: string; line: string };
  site: string;
  categories: AwardCategory[];
}

const FINALIST = { label: "Finalist", line: "Finalist for" };
const SHORTLISTED = { label: "Shortlisted", line: "Shortlisted for" };
const NOMINEE = { label: "Nominee", line: "Nominated for" };

const LITERARY = ["literary-fiction", "historical-fiction", "classics"];

export const AWARDS: readonly Award[] = [
  {
    slug: "pulitzer",
    name: "Pulitzer Prize",
    short: "Pulitzer",
    group: "Fiction and nonfiction",
    about: "American writing at its best, chosen every spring since 1917.",
    runnerUp: FINALIST,
    site: "https://www.pulitzer.org",
    categories: [
      { slug: "fiction", name: "Fiction", prize: "the Pulitzer Prize for Fiction", genres: LITERARY },
      { slug: "nonfiction", name: "General nonfiction", prize: "the Pulitzer Prize for General Nonfiction", genres: ["politics", "science", "nature", "true-crime"] },
      { slug: "history", name: "History", prize: "the Pulitzer Prize for History", genres: ["history"] },
      { slug: "biography", name: "Biography", prize: "the Pulitzer Prize for Biography", genres: ["biography"] },
      { slug: "memoir", name: "Memoir", prize: "the Pulitzer Prize for Memoir", genres: ["memoir"] },
      { slug: "poetry", name: "Poetry", prize: "the Pulitzer Prize for Poetry", genres: ["poetry"] },
    ],
  },
  {
    slug: "national-book-award",
    name: "National Book Award",
    short: "National Book Award",
    group: "Fiction and nonfiction",
    about: "The best American books of the year, picked by writers since 1950.",
    runnerUp: FINALIST,
    site: "https://www.nationalbook.org",
    categories: [
      { slug: "fiction", name: "Fiction", prize: "the National Book Award for Fiction", genres: LITERARY },
      { slug: "nonfiction", name: "Nonfiction", prize: "the National Book Award for Nonfiction", genres: ["history", "memoir", "politics", "science"] },
      { slug: "young-people", name: "Young people's literature", prize: "the National Book Award for Young People's Literature", genres: ["young-adult", "children"] },
    ],
  },
  {
    slug: "booker",
    name: "Booker Prize",
    short: "Booker",
    group: "Fiction and nonfiction",
    about: "The best novel in English published in the UK or Ireland, since 1969.",
    runnerUp: SHORTLISTED,
    site: "https://thebookerprizes.com",
    categories: [{ slug: "fiction", name: "Fiction", prize: "the Booker Prize", genres: LITERARY }],
  },
  {
    slug: "international-booker",
    name: "International Booker Prize",
    short: "International Booker",
    group: "Fiction and nonfiction",
    about: "The best fiction translated into English, one book a year since 2016.",
    runnerUp: SHORTLISTED,
    site: "https://thebookerprizes.com",
    categories: [{ slug: "fiction", name: "Fiction", prize: "the International Booker Prize", genres: ["literary-fiction", "short-stories"] }],
  },
  {
    slug: "womens-prize",
    name: "Women's Prize for Fiction",
    short: "Women's Prize",
    group: "Fiction and nonfiction",
    about: "The best novel in English by a woman, since 1996.",
    runnerUp: SHORTLISTED,
    site: "https://womensprize.com",
    categories: [{ slug: "fiction", name: "Fiction", prize: "the Women's Prize for Fiction", genres: LITERARY }],
  },
  {
    slug: "hugo",
    name: "Hugo Award",
    short: "Hugo",
    group: "Science fiction, fantasy and horror",
    about: "The best science fiction or fantasy novel, voted by fans since 1953.",
    runnerUp: FINALIST,
    site: "https://www.thehugoawards.org",
    categories: [{ slug: "novel", name: "Best novel", prize: "the Hugo Award for Best Novel", genres: ["science-fiction", "fantasy", "dystopian"] }],
  },
  {
    slug: "nebula",
    name: "Nebula Award",
    short: "Nebula",
    group: "Science fiction, fantasy and horror",
    about: "The best science fiction or fantasy novel, voted by fellow writers since 1965.",
    runnerUp: FINALIST,
    site: "https://nebulas.sfwa.org",
    categories: [{ slug: "novel", name: "Best novel", prize: "the Nebula Award for Best Novel", genres: ["science-fiction", "fantasy", "dystopian"] }],
  },
  {
    slug: "world-fantasy",
    name: "World Fantasy Award",
    short: "World Fantasy Award",
    group: "Science fiction, fantasy and horror",
    about: "The best fantasy novel of the year, since 1975.",
    runnerUp: NOMINEE,
    site: "https://worldfantasy.org",
    categories: [{ slug: "novel", name: "Best novel", prize: "the World Fantasy Award for Best Novel", genres: ["fantasy"] }],
  },
  {
    slug: "bram-stoker",
    name: "Bram Stoker Award",
    short: "Bram Stoker Award",
    group: "Science fiction, fantasy and horror",
    about: "The best horror novel, chosen by horror writers since 1987.",
    runnerUp: NOMINEE,
    site: "https://www.thebramstokerawards.com",
    categories: [{ slug: "novel", name: "Best novel", prize: "the Bram Stoker Award for Best Novel", genres: ["horror"] }],
  },
  {
    slug: "edgar",
    name: "Edgar Award",
    short: "Edgar",
    group: "Mystery",
    about: "The best mystery novel, chosen by the Mystery Writers of America since 1954.",
    runnerUp: NOMINEE,
    site: "https://edgarawards.com",
    categories: [{ slug: "novel", name: "Best novel", prize: "the Edgar Award for Best Novel", genres: ["mystery", "thriller", "true-crime"] }],
  },
  {
    slug: "newbery",
    name: "Newbery Medal",
    short: "Newbery",
    group: "Young readers",
    about: "The best American children's book, picked by librarians since 1922.",
    runnerUp: { label: "Honor book", line: "Honor book for" },
    site: "https://www.ala.org/alsc/awardsgrants/bookmedia/newbery",
    categories: [{ slug: "medal", name: "Medal", prize: "the Newbery Medal", genres: ["children"] }],
  },
  {
    slug: "printz",
    name: "Printz Award",
    short: "Printz",
    group: "Young readers",
    about: "The best book for teens, picked by librarians since 2000.",
    runnerUp: { label: "Honor book", line: "Honor book for" },
    site: "https://www.ala.org/yalsa/printz",
    categories: [{ slug: "award", name: "Award", prize: "the Michael L. Printz Award", genres: ["young-adult"] }],
  },
  {
    slug: "eisner",
    name: "Eisner Award",
    short: "Eisner",
    group: "Comics",
    about: "The best graphic novels, from the Oscars of comics, since 1988.",
    runnerUp: NOMINEE,
    site: "https://www.comic-con.org/awards/eisner-awards",
    categories: [{ slug: "graphic-novel", name: "Best graphic album", prize: "the Eisner Award for Best Graphic Album", genres: ["graphic-novels"] }],
  },
];

/** The award everybody has heard of is always among a reader's, whatever they read. */
const FOR_ANYONE = "pulitzer/fiction";
/** For a reader whose genres no award covers, or who hasn't said what they like. */
const WELL_KNOWN = [FOR_ANYONE, "booker/fiction", "national-book-award/fiction"];

const isWork = (id: unknown): id is string => typeof id === "string" && /^OL\d+W$/.test(id);

function entry(line: AwardLine, won: boolean): AwardEntry {
  const [title, authors, work] = line;
  return { title: String(title), authors: Array.isArray(authors) ? authors : authors ? [authors] : [], won, workId: isWork(work) ? work : null };
}

/** One category of an award's list, newest year first. */
export function awardYears(file: AwardFile, category: string): AwardYear[] {
  return Object.entries(file[category] ?? {})
    .map(([year, { won, up }]) => ({ year: Number(year), entries: [...won.map((l) => entry(l, true)), ...up.map((l) => entry(l, false))] }))
    .sort((a, b) => b.year - a.year);
}

/** "Won the Pulitzer, 2025" on a card, "Won the Pulitzer Prize for Fiction, 2025" on a book's page. */
export function awardLine(award: Award, category: AwardCategory, year: number, won: boolean, length: "short" | "full"): string {
  const prize = length === "short" ? `the ${award.short}` : category.prize;
  return `${won ? "Won" : award.runnerUp.line} ${prize}, ${year}`;
}

/** The decades a category covers, newest first: [2020, 2010, …]. */
export const decadesOf = (years: AwardYear[]): number[] => [...new Set(years.map((y) => decadeOf(y.year)))].sort((a, b) => b - a);
export const decadeOf = (year: number): number => Math.floor(year / 10) * 10;

/** Nobody won: the Pulitzer for fiction in 2012, among others. */
export const noWinner = (year: AwardYear): boolean => !year.entries.some((e) => e.won);

export interface AwardPick {
  award: Award;
  category: AwardCategory;
}

/** Every category, in the order of the page. */
export const AWARD_CATEGORIES: readonly AwardPick[] = AWARDS.flatMap((award) => award.categories.map((category) => ({ award, category })));

/**
 * The awards whose books a reader gets on Discover: up to three for their genres, the favorite
 * genre's first, and the Pulitzer for fiction. A genre picked in the filter counts alone.
 */
export function awardsForReader(genres: string[], filter: string | null, has: (award: string, category: string) => boolean = () => true): AwardPick[] {
  const all = AWARD_CATEGORIES.filter((x) => has(x.award.slug, x.category.slug));
  const picked: AwardPick[] = [];
  const lists = (filter ? [filter] : genres).map((g) => all.filter((x) => x.category.genres.includes(g)));
  // Round by round: the first award of each genre, then the second of each.
  for (let round = 0; picked.length < 3 && lists.some((l) => l.length > round); round++)
    for (const list of lists) if (list[round] && !picked.includes(list[round]) && picked.length < 3) picked.push(list[round]);
  if (filter) return picked;
  const known = picked.length > 0 ? [FOR_ANYONE] : WELL_KNOWN;
  return [...picked, ...all.filter((x) => known.includes(`${x.award.slug}/${x.category.slug}`) && !picked.includes(x))];
}

/** A book on an award's list, with what its card says about it. */
export interface AwardBook {
  entry: AwardEntry;
  reason: string;
}

/**
 * The newest year of each of these awards: every winner, then every nominee, nobody left out. A
 * book that was up for two of them is there once, and says both.
 */
export function newestOf(picks: AwardPick[], list: (award: string, category: string) => AwardYear[]): AwardBook[] {
  const books = picks.flatMap(({ award, category }) => {
    const [newest] = list(award.slug, category.slug);
    return newest ? newest.entries.map((entry) => ({ entry, reason: awardLine(award, category, newest.year, entry.won, "short") })) : [];
  });
  const once = new Map<string, AwardBook>();
  for (const b of [...books.filter((b) => b.entry.won), ...books.filter((b) => !b.entry.won)]) {
    const key = matchKey(b.entry.workId, b.entry.title, b.entry.authors);
    const same = once.get(key);
    once.set(key, same ? { ...same, reason: `${same.reason} · ${b.reason}` } : b);
  }
  return [...once.values()];
}

/** How many of a category's winning books are among `read` (every key of each book: see keysFor). */
export function winnersRead(years: AwardYear[], read: ReadonlySet<string>): { read: number; total: number } {
  const winners = years.flatMap((y) => y.entries.filter((e) => e.won));
  return {
    read: winners.filter((e) => keysFor(e.workId, e.title, e.authors).some((k) => read.has(k))).length,
    total: winners.length,
  };
}

export const awardBySlug = (slug: string): Award | null => AWARDS.find((a) => a.slug === slug) ?? null;

/** An award's page, on one of its categories and views. */
export function awardHref(slug: string, { category, view, decade }: { category?: string; view?: "years" | "winners"; decade?: number } = {}): string {
  const q = new URLSearchParams();
  if (category) q.set("category", category);
  if (view === "winners") q.set("view", view);
  else if (decade) q.set("decade", String(decade));
  return `/shelf/discover/awards/${slug}${q.size > 0 ? `?${q}` : ""}`;
}

/** "You've read 12 of 98 winners" */
export const readLine = ({ read, total }: { read: number; total: number }): string => `You've read ${read} of ${counted(total, "winner")}`;
