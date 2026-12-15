import { genresFromSubjects } from "./genres";
import {
  bayesianScore,
  isCollection,
  isOddEdition,
  parseOpenLibraryWorks,
  seriesHint,
  type OpenLibraryWork,
} from "./discovery";

// Kept here too, where the similar-books guards were first written.
export { isCollection };

/**
 * "Similar books": matches books on the specific things Open Library says they're about
 * ("space flight", "survival", "hard science fiction") rather than one broad genre, so two
 * readers who loved different sci-fi books get different suggestions. Pure helpers; the
 * Open Library calls are in src/lib/discovery.ts.
 */

// ---------------------------------------------------------------------------
// Subjects
// ---------------------------------------------------------------------------

/** Subjects that say nothing about the story: shelving, editions, prizes, languages. */
const NOISE = [
  /^nyt:|^award:|^series:|^place:|^person:|^time:|^genre:|^form:|^subject:/,
  /bestseller|new york times|large (type|print)|accessible book|protected daisy|in library|lending library/,
  /open library|long now manual|reading level|staff picks|book set|^books?$|^stories$|^literature$/,
  /fictional works|translations? (into|from)|imprints|language materials|language$|^readers$/,
  /history and criticism|outlines, syllabi|study guides|juvenile literature|^juvenile|^teens?$|adult books for young adults|^series$|winner$/,
  /film adaptations|media tie-in|^general$|^popular works$|^anecdotes$|^roman$|^romans, nouvelles$|^novela$/,
  // Language-learning shelving: graded readers and simplified retellings, not what a book is about.
  /textbooks for foreign speakers|readers for new literates|english as a (second|foreign) language|graded readers?|^readers \(|reading materials|study and teaching|simplified|^authors$|^adaptations$|dictionaries/,
  /\d/, // call numbers, dates and years ("813.54", "Twenty-first century" stays: it has no digits)
];

/** Words that only say what kind of book it is, at genre level. Kept out of the overlap. */
const BROAD = new Set([
  "fiction",
  "science fiction",
  "fantasy",
  "fantasy fiction",
  "romance",
  "love stories",
  "horror",
  "horror fiction",
  "horror tales",
  "thrillers",
  "thriller",
  "suspense",
  "suspense fiction",
  "mystery",
  "mystery fiction",
  "detective and mystery stories",
  "mystery and detective stories",
  "crime",
  "literary",
  "literary fiction",
  "psychological fiction",
  "psychological",
  "historical fiction",
  "historical",
  "adventure",
  "adventure stories",
  "adventure fiction",
  "action & adventure",
  "adventure and adventurers",
  "classics",
  "classic literature",
  "humor",
  "humorous",
  "humorous fiction",
  "humorous stories",
  "young adult",
  "young adult fiction",
  "juvenile fiction",
  "children's fiction",
  "children's stories",
  "children's literature",
  "graphic novels",
  "comic books, strips",
  "short stories",
  "drama",
  "biography",
  "history",
  "nonfiction",
  "biographies",
  "contemporary",
  "women",
  "family",
  "life",
  "friendship",
  "love",
  "death",
  "interpersonal relations",
  "good and evil",
  "man-woman relationships",
  "american fiction",
  "english fiction",
  "speculative fiction",
  "war stories",
  "war",
  "magic",
  "space opera",
]);

/** Spellings of the same idea. Keys are already lower-cased and tidied. */
const SAME: Record<string, string> = {
  "hard sci-fi": "hard science fiction",
  "hard science-fiction": "hard science fiction",
  "sci-fi": "science fiction",
  "science-fiction": "science fiction",
  "manned space flight": "space flight",
  "interplanetary voyages": "space flight",
  "space travel": "space flight",
  "interstellar travel": "space flight",
  "exploration of outer space": "space flight",
  "survival stories": "survival",
  "survival skills": "survival",
  "wilderness survival": "survival",
  "survival after airplane accidents, shipwrecks": "survival",
  "shipwreck survival": "survival",
  "airplane crash survival": "survival",
  "survival at sea": "survival",
  "human-alien encounters": "alien contact",
  "extraterrestrial beings": "alien contact",
  "first contact": "alien contact",
  "apocalyptic & post-apocalyptic": "post-apocalyptic",
  "apocalyptic literature": "post-apocalyptic",
  apocalypse: "post-apocalyptic",
  "end of the world": "post-apocalyptic",
  dystopian: "dystopias",
  distopian: "dystopias",
  dystopia: "dystopias",
  "dystopian fiction": "dystopias",
  "artificial intelligence": "artificial intelligence",
  robots: "robots",
  "time-travel": "time travel",
  "magic realism": "magical realism",
  "fairy tales": "fairy tales",
  "epic fantasy": "epic fantasy",
  epic: "epic fantasy",
  "fantasy, epic": "epic fantasy",
  "epic fiction": "epic fantasy",
  "haunted houses": "haunted houses",
  "ghost stories": "ghosts",
  ghost: "ghosts",
  "private investigators": "detectives",
  "women detectives": "detectives",
  "police procedural": "police",
  "serial murderers": "serial killers",
  "serial murders": "serial killers",
  "disappeared persons": "missing persons",
  "married people": "marriage",
  "husbands and wives": "marriage",
  husbands: "marriage",
  wives: "marriage",
  magicians: "magicians",
  magician: "magicians",
  wizards: "magicians",
  orphan: "orphans",
  "homeless children": "orphans",
  "coming of age": "coming-of-age",
  "quests (expeditions)": "quests",
};

/**
 * Open Library mixes in subjects from other languages' catalogues ("Fin du monde",
 * "Amerikanisches Englisch", "Chang pian xiao shuo"). A word from this list marks one.
 */
const FOREIGN = new Set(
  (
    "du de la le les des del los las y el en und der die das englisch amerikanisches xiao shuo pian zhang chang " +
    "wen xue tong zhong novela novelas roman romans nouvelles magia magos asesinos esposos esposas personas " +
    "casadas desaparecidos supervivencia islas historia cuentos terror astronautes astronautas spatial monde fin " +
    "ciencia ficcion ficción ruimtevaart leefmilieu illustraties frans estados unidos vuelo espacial tripulado " +
    "conspiraciones contrabando luna physiciens astronautique astronomie astronotlar biyografi anekdotlar " +
    "jeunesse littérature literatura literatur kinderbuch erzählung fantastique policier ciencia-ficción"
  ).split(" "),
);

/** Words that only name a kind of book: a subject made only of these is genre-level. */
const GENRE_WORDS = new Set(
  (
    "fiction stories story mystery mysteries detective detectives and & thriller thrillers suspense crime " +
    "fantasy science romance horror tales novel novels literary literature general adventure adventures " +
    "action contemporary popular modern classic classics"
  ).split(" "),
);

const NATIONALITY =
  /^(american|british|english|chinese|french|german|japanese|canadian|australian|irish|russian|spanish|italian|scottish|indic|nigerian|korean|swedish|norwegian|danish) /;

/** Prefixes that only say "this is fiction": "Fiction, science fiction, hard science fiction". */
const FICTION_PATH = /^(fiction|juvenile fiction|young adult fiction|comics & graphic novels)$/;

/**
 * One Open Library subject, tidied: lower case, no "-- Fiction" or ", fiction" tail, the
 * last step of a "Fiction / Science Fiction / Hard Science Fiction" path, synonyms joined.
 * Null when it's shelving noise.
 */
export function tidySubject(raw: string): string | null {
  let s = raw.toLowerCase().trim().replace(/\s+/g, " ").replace(/["“”]/g, "");
  if (!s || !/^[\x20-\x7e]+$/.test(s)) return null; // other languages: our searches are English
  if (NOISE.some((r) => r.test(s))) return null;
  // "Fiction / Science Fiction / Hard Science Fiction" and "Fiction, science fiction, hard science fiction".
  const path = s.split(/\s+\/\s+|,\s+/);
  if (path.length > 1 && FICTION_PATH.test(path[0])) s = path[path.length - 1];
  s = s
    .replace(/\s*--\s*fiction\.?$/, "")
    .replace(/,\s*fiction\.?$/, "")
    .replace(/\s+in (fiction|literature)$/, "")
    .replace(/\s*\((title|fictitious character)\)$/, "")
    .replace(/\.$/, "")
    .replace(NATIONALITY, "")
    .trim();
  if (!s || NOISE.some((r) => r.test(s))) return null;
  const words = s.split(/[\s,/-]+/).filter(Boolean);
  if (words.some((w) => FOREIGN.has(w))) return null;
  if (/(chronicles?|series|saga|cycle|trilogy|sequence)$/.test(s) && words.length > 1) return null; // a series' own name
  if (s === "crimes against" || s === "fiction") return null;
  const tidy = SAME[s] ?? s;
  return words.every((w) => GENRE_WORDS.has(w)) && !SAME[s] ? (BROAD.has(tidy) ? tidy : "fiction") : tidy;
}

export interface SubjectProfile {
  /** Specific subjects, at most 12, in Open Library's order. */
  specific: string[];
  /** Genre slugs (src/domain/genres.ts). */
  genres: string[];
  fiction: boolean;
}

const NONFICTION = new Set([
  "biography",
  "memoir",
  "history",
  "true-crime",
  "science",
  "psychology",
  "philosophy",
  "self-help",
  "business",
  "politics",
  "religion",
  "nature",
  "travel",
  "cooking",
]);

/** What a book is about, from its Open Library subjects. */
export function subjectProfile(subjects: unknown): SubjectProfile {
  const list = Array.isArray(subjects) ? subjects.filter((s): s is string => typeof s === "string") : [];
  const specific: string[] = [];
  for (const raw of list.slice(0, 80)) {
    const s = tidySubject(raw);
    if (s && !BROAD.has(s) && !specific.includes(s)) specific.push(s);
  }
  const genres = genresFromSubjects(list, 5);
  const fictionWords = list.some((s) => /\bfiction\b|\bnovel\b|stories\b|^form:novel|^genre:/i.test(s));
  const nonfictionGenre = genres.length > 0 && genres.every((g) => NONFICTION.has(g));
  return { specific: specific.slice(0, 12), genres, fiction: fictionWords && !nonfictionGenre };
}

/** Subjects worth searching on: the specific ones, most telling first. */
export function searchSubjects(profile: SubjectProfile, max = 6): string[] {
  // Two- and three-word subjects ("space flight", "memory disorders") say more than one
  // word ("planets"); very long ones ("survival after airplane accidents, shipwrecks") rarely match.
  const scored = profile.specific.map((s, i) => {
    const words = s.split(" ").length;
    const fit = words >= 2 && words <= 4 ? 2 : words === 1 ? 1 : 0;
    return { s, rank: fit * 100 - i };
  });
  return scored
    .sort((a, b) => b.rank - a.rank)
    .slice(0, max)
    .map((x) => x.s);
}

// ---------------------------------------------------------------------------
// Matching
// ---------------------------------------------------------------------------

/**
 * Genres that change what a book *is*. A candidate with one of these that the seed lacks
 * is a different kind of book (Six of Crows under a sci-fi seed, Hatchet under an adult
 * novel), however many subjects they share.
 */
const DEFINING = [
  "fantasy",
  "romance",
  "horror",
  "children",
  "young-adult",
  "graphic-novels",
  "poetry",
  "plays",
  "short-stories",
];

export function genreConflict(seed: string[], candidate: string[]): boolean {
  return candidate.some((g) => DEFINING.includes(g) && !seed.includes(g));
}

/** A series number in Open Library's own subject tags ("series:Skyward"), when it's there. */
export function seriesTag(subjects: unknown): string | null {
  if (!Array.isArray(subjects)) return null;
  const tag = subjects.find((s): s is string => typeof s === "string" && /^series:/i.test(s));
  return tag ? tag.slice(7).replace(/_/g, " ").trim() || null : null;
}

export interface SimilarWork extends OpenLibraryWork {
  /** Raw Open Library subjects, for the overlap. */
  subjects: string[];
}

/** Open Library search results, keeping each work's raw subjects for the overlap. */
export function parseSimilarWorks(json: unknown): SimilarWork[] {
  const docs = (json as { docs?: { key?: unknown; subject?: unknown }[] } | null)?.docs;
  const subjects = new Map<string, string[]>();
  for (const d of Array.isArray(docs) ? docs : []) {
    if (typeof d.key !== "string") continue;
    const list = Array.isArray(d.subject) ? d.subject.filter((x): x is string => typeof x === "string") : [];
    subjects.set(d.key.replace(/^\/works\//, ""), list.slice(0, 80));
  }
  return parseOpenLibraryWorks(json).map((w) => ({
    ...w,
    subjects: subjects.get(w.candidate.openLibraryId ?? "") ?? [],
  }));
}

export interface SimilarMatch {
  work: OpenLibraryWork;
  /** The subjects it shares with the seed, most telling first. */
  shared: string[];
  score: number;
}

export interface SimilarOptions {
  /** Open Library work ids to leave out (the seed itself, other editions). */
  exclude?: Set<string>;
  /** Subjects the reader keeps turning down: each one costs a match a point. */
  disliked?: Set<string>;
  /** Fewest shared specific subjects to count as similar. */
  minShared?: number;
}

/**
 * Ranks candidates by how much they share with the seed: specific subjects first, then a
 * well-rated tie-break. Drops other kinds of book, box sets and later books in a series
 * (the caller checks series against what the reader has read).
 */
export function rankSimilar(seed: SubjectProfile, works: SimilarWork[], opts: SimilarOptions = {}): SimilarMatch[] {
  const minShared = opts.minShared ?? 2;
  const seedSet = new Set(seed.specific);
  const out: SimilarMatch[] = [];
  for (const w of works) {
    const id = w.candidate.openLibraryId;
    if (id && opts.exclude?.has(id)) continue;
    if (isOddEdition(w.candidate.title, w.candidate.subtitle, w.genres)) continue;
    const p = subjectProfile(w.subjects);
    if (seed.fiction && !p.fiction) continue;
    if (!seed.fiction && p.fiction) continue;
    if (genreConflict(seed.genres, p.genres)) continue;
    const shared = p.specific.filter((s) => seedSet.has(s));
    if (shared.length < minShared) continue;
    const penalty = opts.disliked ? p.specific.filter((s) => opts.disliked!.has(s)).length : 0;
    // Shared subjects dominate; rating (about 3 to 4.6) only breaks ties between equals.
    const score = shared.length * 2 - penalty * 1.5 + (bayesianScore(w.rating, w.wantToRead) - 3.5);
    out.push({
      work: { ...w, genres: w.genres.length ? w.genres : p.genres },
      shared: shared.sort((a, b) => seed.specific.indexOf(a) - seed.specific.indexOf(b)),
      score,
    });
  }
  return out.sort((a, b) => b.score - a.score);
}

/**
 * Similar books, strictest first: two or more shared subjects. When that finds too few
 * (books with thin subject lists, like most thrillers), one shared subject is enough for
 * a book of the same main genre.
 */
export function similarBooks(
  seed: SubjectProfile,
  works: SimilarWork[],
  opts: SimilarOptions = {},
  want = 8,
): SimilarMatch[] {
  const strict = rankSimilar(seed, works, { ...opts, minShared: 2 });
  if (strict.length >= want || !seed.genres[0]) return strict;
  const main = seed.genres[0];
  const taken = new Set(strict.map((m) => m.work.candidate.openLibraryId));
  const loose = rankSimilar(seed, works, { ...opts, minShared: 1 }).filter(
    (m) =>
      !taken.has(m.work.candidate.openLibraryId) &&
      subjectProfile((m.work as SimilarWork).subjects).genres.includes(main),
  );
  return [...strict, ...loose];
}

/** "The Expanse, Book 5", "Liveship Traders (2)", "The liveship traders -- bk. II", "Kingkiller Chronicle ; day 2" */
export function parseEditionSeries(text: string): { name: string; position: number } | null {
  const t = text.replace(/\s+/g, " ").trim();
  const m =
    /^(.+?)\s*(?:[,;:(]|--)\s*(?:book|bk\.?|vol(?:ume)?\.?|no\.?|number|part|day|#)?\s*([0-9]{1,3}|[ivx]{1,6})\)?\.?$/i.exec(
      t,
    ) ?? /^(.+?)\s+(?:book|bk\.?|vol(?:ume)?\.?|no\.?|#)\s*([0-9]{1,3}|[ivx]{1,6})\.?$/i.exec(t);
  if (!m) return null;
  const position = /^\d+$/.test(m[2]) ? Number(m[2]) : roman(m[2]);
  const name = m[1].replace(/[\s,;:(-]+$/, "").trim();
  return position && name ? { name, position } : null;
}

function roman(s: string): number {
  const v: Record<string, number> = { i: 1, v: 5, x: 10 };
  const chars = s.toLowerCase().split("");
  let n = 0;
  chars.forEach((c, i) => {
    const cur = v[c] ?? 0;
    const next = v[chars[i + 1]] ?? 0;
    n += cur < next ? -cur : cur;
  });
  return n;
}

const PUBLISHER_LINE =
  /\b(library|classics?|books|press|paperbacks?|editions?|collection|reader|readers|penguin|bantam|ballantine|del rey|ace|tor|vintage|signet|pocket|perennial|harper|everyman|oxford|world's|masterworks|imprint|large print|g\.k\. hall|thorndike|wheeler|chivers|audio|unabridged)\b/i;

/**
 * The series and number a work's editions agree on, from Open Library's
 * /works/<id>/editions.json entries (each `series` is a list of strings).
 */
export function seriesFromEditions(json: unknown): { name: string; position: number } | null {
  const entries = (json as { entries?: { series?: unknown }[] } | null)?.entries;
  if (!Array.isArray(entries)) return null;
  const votes = new Map<string, { name: string; position: number; n: number }>();
  for (const e of entries) {
    const list = Array.isArray(e.series) ? e.series : [];
    for (const raw of list) {
      if (typeof raw !== "string") continue;
      const hit = parseEditionSeries(raw);
      // Publishers number their lines too ("Penguin modern classics ; 45"): not a story series.
      if (!hit || hit.position > 20 || PUBLISHER_LINE.test(hit.name)) continue;
      const k = `${hit.name.toLowerCase().replace(/^the\s+/, "")}|${hit.position}`;
      const v = votes.get(k);
      votes.set(k, v ? { ...v, n: v.n + 1 } : { ...hit, n: 1 });
    }
  }
  const best = [...votes.values()].sort((a, b) => b.n - a.n)[0];
  return best ? { name: best.name, position: best.position } : null;
}

/** True when a title says it's book 2 or later in a series. */
export function laterInSeries(title: string, subtitle: string | null = null): boolean {
  const h = seriesHint(title, subtitle);
  return !!h && h.position > 1;
}

/** "Space flight and survival, like Project Hail Mary" */
export function similarReason(shared: string[], seedTitle: string): string {
  const [a, b] = shared;
  const what = b ? `${cap(a)} and ${b}` : cap(a);
  return `${what}, like ${shortTitle(seedTitle)}`;
}

/** "Shares space flight, survival and hard science fiction" */
export function sharedNote(subjects: string[]): string {
  const s = subjects.slice(0, 3);
  if (s.length === 0) return "";
  if (s.length === 1) return `About ${s[0]}`;
  return `Shares ${s.slice(0, -1).join(", ")} and ${s[s.length - 1]}`;
}

const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

/** "Project Hail Mary: A Novel" -> "Project Hail Mary" */
export function shortTitle(title: string): string {
  return title.replace(/\s*[:(].*$/, "").trim() || title;
}

/** The Open Library query for books on any of these subjects, fiction only when the seed is. */
export function similarQuery(subjects: string[], fiction: boolean): string {
  const any = subjects.map((s) => `subject:"${s.replace(/"/g, "")}"`).join(" OR ");
  return fiction ? `(${any}) AND subject:"fiction"` : `(${any})`;
}

// ---------------------------------------------------------------------------
// Several favourites at once
// ---------------------------------------------------------------------------

/**
 * One profile for what several favourite books have in common: the specific subjects that
 * two or more of them share, most shared first. Null when they share too little.
 */
export function blendProfiles(profiles: SubjectProfile[]): SubjectProfile | null {
  const usable = profiles.filter((p) => p.specific.length >= 2);
  if (usable.length < 2) return null;
  const counts = new Map<string, { n: number; first: number }>();
  usable.forEach((p, i) => {
    for (const s of new Set(p.specific)) {
      const c = counts.get(s);
      counts.set(s, c ? { n: c.n + 1, first: c.first } : { n: 1, first: i * 100 + p.specific.indexOf(s) });
    }
  });
  const specific = [...counts]
    .filter(([, c]) => c.n >= 2)
    .sort((a, b) => b[1].n - a[1].n || a[1].first - b[1].first)
    .map(([s]) => s)
    .slice(0, 12);
  if (specific.length < 2) return null;
  const fiction = usable.filter((p) => p.fiction).length * 2 >= usable.length;
  const genres = [...new Set(usable.filter((p) => p.fiction === fiction).flatMap((p) => p.genres))];
  return { specific, genres, fiction };
}

/** Of the favourites, the one a match has most in common with, for its "like X" reason. */
export function closestSeed<T extends { profile: SubjectProfile }>(
  matchSubjects: string[],
  seeds: T[],
): { seed: T; shared: string[] } | null {
  let best: { seed: T; shared: string[] } | null = null;
  for (const seed of seeds) {
    const shared = matchSubjects.filter((s) => seed.profile.specific.includes(s));
    if (shared.length > 0 && (!best || shared.length > best.shared.length)) best = { seed, shared };
  }
  return best;
}

/** "Piranesi, Circe and 2 more" */
export function titleList(titles: string[]): string {
  const t = titles.map(shortTitle);
  if (t.length <= 2) return t.join(" and ");
  if (t.length === 3) return `${t[0]}, ${t[1]} and ${t[2]}`;
  return `${t[0]}, ${t[1]} and ${t.length - 2} more`;
}

/**
 * The best common ground among favourites: all of them, else the pair with most in common,
 * else the single favourite Open Library knows best. `members` are indexes into `profiles`.
 */
export function bestBlend(profiles: SubjectProfile[]): { profile: SubjectProfile; members: number[] } | null {
  const usable = profiles.map((p, i) => ({ p, i })).filter(({ p }) => p.specific.length >= 2);
  if (usable.length === 0) return null;
  if (usable.length === 1) return { profile: usable[0].p, members: [usable[0].i] };
  const all = blendProfiles(usable.map((u) => u.p));
  // Only the favourites that share in it count as members.
  if (all)
    return {
      profile: all,
      members: usable.filter((u) => u.p.specific.some((x) => all.specific.includes(x))).map((u) => u.i),
    };
  let best: { profile: SubjectProfile; members: number[] } | null = null;
  for (let a = 0; a < usable.length; a++) {
    for (let b = a + 1; b < usable.length; b++) {
      const pair = blendProfiles([usable[a].p, usable[b].p]);
      if (pair && (!best || pair.specific.length > best.profile.specific.length))
        best = { profile: pair, members: [usable[a].i, usable[b].i] };
    }
  }
  if (best) return best;
  const richest = [...usable].sort((x, y) => y.p.specific.length - x.p.specific.length)[0];
  return { profile: richest.p, members: [richest.i] };
}
