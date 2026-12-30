import { formatCount } from "./words";
/**
 * Choosing a book's cover from its editions.
 *
 * Open Library gives every "work" (the book in the abstract) one cover, but that cover is
 * often whichever edition was scanned first: a Spanish translation, a large-print reissue,
 * or a square audiobook tile. Here we score the work's editions and pick a cover in the
 * reader's language, from a normal print or ebook edition, preferring the original
 * publication's art. Pure functions, so they're tested without the network.
 */

export const OPEN_LIBRARY_COVER = /^https:\/\/covers\.openlibrary\.org\/b\/id\/(\d{1,12})-[SML]\.jpg$/;

export const coverUrlForId = (id: number, size: "M" | "L" = "L") =>
  `https://covers.openlibrary.org/b/id/${id}-${size}.jpg`;

/** Open Library cover id from one of our cover URLs, or null. */
export function coverIdFromUrl(url: string | null | undefined): number | null {
  const m = url ? OPEN_LIBRARY_COVER.exec(url) : null;
  return m ? Number(m[1]) : null;
}

/** ISO 639-1 codes (as browsers and iPhones send them) to Open Library's MARC codes. */
const MARC: Record<string, string> = {
  en: "eng", es: "spa", fr: "fre", de: "ger", it: "ita", pt: "por", nl: "dut", sv: "swe",
  da: "dan", no: "nor", nb: "nor", fi: "fin", pl: "pol", ru: "rus", ja: "jpn", zh: "chi",
  ko: "kor", cs: "cze", tr: "tur", el: "gre", he: "heb", ar: "ara", hu: "hun", ro: "rum",
};

/** The reader's preferred language from an Accept-Language header, as a MARC code. */
export function preferredLanguage(acceptLanguage: string | null | undefined): string {
  for (const part of (acceptLanguage ?? "").split(",")) {
    const code = part.split(";")[0].trim().slice(0, 2).toLowerCase();
    if (MARC[code]) return MARC[code];
  }
  return "eng";
}

/** MARC code back to the ISO code Open Library search's `lang` parameter takes. */
export function isoLanguage(marc: string): string {
  return Object.entries(MARC).find(([, m]) => m === marc)?.[0] ?? "en";
}

export interface Edition {
  key: string;
  title: string;
  coverId: number;
  languages: string[];
  publisher: string | null;
  publishDate: string | null;
  format: string | null;
  isbn13: string | null;
  /** The edition's other pictures on Open Library, after the main one (`coverId`). */
  otherCovers?: number[];
  /** Readers who shelved this edition on Hardcover, when we asked (see src/lib/covers.ts). */
  readers?: number;
}

export interface CoverOption {
  coverUrl: string;
  /** Edition label, e.g. "Penguin · 2024 · Hardcover". */
  label: string;
  language: string | null;
  recommended: boolean;
  /** The book's cover right now (set by the server when listing). */
  current?: boolean;
}

const str = (v: unknown): string | null => (typeof v === "string" && v.trim() ? v.trim().slice(0, 300) : null);

// https://openlibrary.org/works/OL…W/editions.json
export function parseEditions(json: unknown): Edition[] {
  const entries = (json as { entries?: unknown[] } | null)?.entries;
  if (!Array.isArray(entries)) return [];
  return entries.flatMap((raw) => {
    const e = raw as Record<string, unknown>;
    const covers = Array.isArray(e.covers) ? e.covers.filter((c): c is number => typeof c === "number" && c > 0) : [];
    const [coverId, ...otherCovers] = covers;
    const title = str(e.title);
    if (typeof coverId !== "number" || !title || typeof e.key !== "string") return [];
    const languages = Array.isArray(e.languages)
      ? e.languages.flatMap((l) => {
          const key = (l as { key?: unknown })?.key;
          return typeof key === "string" ? [key.replace("/languages/", "")] : [];
        })
      : [];
    const isbn =
      (Array.isArray(e.isbn_13) ? str(e.isbn_13[0])?.replace(/[^0-9]/g, "") : null) ??
      (Array.isArray(e.isbn_10) ? isbn10to13(str(e.isbn_10[0])) : null);
    return [
      {
        key: e.key.replace("/books/", ""),
        title,
        coverId,
        languages,
        publisher: Array.isArray(e.publishers) ? str(e.publishers[0]) : null,
        publishDate: str(e.publish_date),
        format: str(e.physical_format),
        isbn13: isbn && /^\d{13}$/.test(isbn) ? isbn : null,
        ...(otherCovers.length ? { otherCovers } : {}),
      },
    ];
  });
}

/** ISBN-10 to ISBN-13 (978 prefix, new check digit), or null. */
export function isbn10to13(isbn10: string | null | undefined): string | null {
  const digits = (isbn10 ?? "").replace(/[^0-9Xx]/g, "");
  if (!/^\d{9}[\dXx]$/.test(digits)) return null;
  const body = `978${digits.slice(0, 9)}`;
  const sum = [...body].reduce((acc, d, i) => acc + Number(d) * (i % 2 ? 3 : 1), 0);
  return body + ((10 - (sum % 10)) % 10);
}

const FRACTIONS: Record<string, string> = { "½": "1/2", "¼": "1/4", "¾": "3/4", "⅓": "1/3", "⅔": "2/3", "⅛": "1/8", "⅜": "3/8", "⅝": "5/8", "⅞": "7/8" };

/** "7½" and "7 ½" as "7 1/2", the other way catalogs write it (app.spell_fractions in SQL). */
export function spellFractions(text: string): string {
  return text.replace(/\s*([½¼¾⅓⅔⅛⅜⅝⅞])\s*/g, (_, f: string) => ` ${FRACTIONS[f]} `);
}

/** Lowercase, accents and punctuation stripped, so "Carl’s" matches "Carl's". */
export function titleKey(title: string): string {
  return spellFractions(title)
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    // Any script's letters and digits, so "Пикник на обочине" keeps a key of its own.
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();
}

/**
 * The title to save instead of `saved`, or null to keep it: only for a book still under the
 * work's original title, and never just to drop its first "A" or "The", which Open Library
 * files apart from the title on some editions ("A Short Stay in Hell" became "Short Stay in Hell").
 */
export function titleToSave(saved: string, workTitle: string | null, localTitle: string | null): string | null {
  const key = titleKey(saved);
  if (!localTitle || key !== titleKey(workTitle ?? "")) return null;
  return key.replace(/^(a|an|the) /, "") === titleKey(localTitle) ? null : localTitle;
}

const AUDIO = /audio|audible|\bmp3\b|\bcd\b|cassette|tantor|recorded books|brilliance|blackstone|podium audio/i;
const LARGE_PRINT = /large print|large type|thorndike|wheeler publishing|center point/i;
const STUDY = /study guide|summary of|sparknotes|cliffsnotes|workbook/i;
// Words a non-English listing uses for its binding, so an unlabelled translation that
// kept the original title still loses to the English edition.
const FOREIGN_FORMAT = /broch|taschenbuch|gebunden|tapa|r[uú]stica|brossura|copertina|kartoniert|pocket \(fr\)|poche/i;

/** Best-guess date for ordering; a bare year sorts at the end of that year. */
export function editionTime(date: string | null): number {
  if (!date) return Number.POSITIVE_INFINITY;
  const year = /\b(1[5-9]\d\d|20\d\d)\b/.exec(date)?.[1];
  if (!year) return Number.POSITIVE_INFINITY;
  const parsed = Date.parse(date);
  if (!Number.isNaN(parsed) && /\d{1,2}\D\d{1,2}\D\d{2,4}|[a-z]{3,}\s+\d|\d{4}-\d{2}/i.test(date)) return parsed;
  return Date.UTC(Number(year), 11, 31);
}

/**
 * The work's covers as Open Library's librarians ordered them (first = the main one). Older
 * callers pass the single main cover id.
 */
export type WorkCovers = readonly number[] | number | null;
const coverList = (w: WorkCovers): readonly number[] => (w === null ? [] : typeof w === "number" ? [w] : w);

/**
 * Bonus for an edition whose cover is one the librarians set for the work: the main cover
 * most, the others in their order. Those lists hold the covers people know, where the
 * editions list is whatever got scanned.
 */
function workCoverBonus(coverId: number, workCovers: readonly number[]): number {
  const i = workCovers.indexOf(coverId);
  if (i < 0) return 0;
  // Small for the others: enough to break a tie, never enough to beat the main cover.
  return i === 0 ? 50 : Math.max(1, 10 - i);
}

/**
 * How good an edition's cover is for this reader. Below zero means "never pick it
 * automatically" (wrong language, audiobook tile, large print, study guide).
 */
export function scoreEdition(e: Edition, workTitle: string, lang: string, workCovers: WorkCovers): number {
  const label = [e.title, e.publisher, e.format].filter(Boolean).join(" ");
  if (AUDIO.test(label) || LARGE_PRINT.test(label) || STUDY.test(e.title)) return -1;

  const a = titleKey(e.title);
  const b = titleKey(workTitle);
  const sameTitle = !!a && !!b && (a.startsWith(b) || b.startsWith(a));
  let score: number;
  if (e.languages.length) {
    if (!e.languages.includes(lang)) return -1;
    score = 100;
  } else {
    // Unlabelled: trust it only when the title matches (in an English-language catalog,
    // a translation usually shows its own title) and the binding isn't described in
    // another language.
    // Other readers fall back to English (see pickCover) rather than guess.
    if (lang !== "eng" || !sameTitle || (e.format && FOREIGN_FORMAT.test(e.format))) return -1;
    score = 60;
  }
  return score + workCoverBonus(e.coverId, coverList(workCovers));
}

const PUBLISHER_NOISE = /\b(the|books?|publishing|publishers?|group|inc|llc|ltd|co|company|press|fantasy|classics?|paperbacks?)\b/g;

/** "Tor Fantasy", "Tor Books" and "TOR" are one publisher line: its first real word. */
export function publisherLine(publisher: string | null): string | null {
  if (!publisher) return null;
  const words = titleKey(publisher).replace(PUBLISHER_NOISE, " ").trim().split(/\s+/);
  return words[0] || null;
}

/** Fewer Hardcover readers than this is noise (one person's odd copy), not popularity. */
export const MIN_READERS = 3;
const readersOf = (e: Edition) => ((e.readers ?? 0) >= MIN_READERS ? e.readers ?? 0 : 0);

/**
 * An ISBN still printed this long after its first printing has most likely had new art since.
 * Two records closer together are the same book listed twice, with dates that are often a guess.
 */
const REPRINTED_MS = 5 * 365 * 86_400_000;

/**
 * Editions with a usable cover, best first. Among the editions that pass the checks: the one
 * the most readers shelved on Hardcover (the cover people know); then the score (the
 * librarians' work covers); then the publisher line with the most editions (a book's
 * mainstream publisher reprints it again and again, where a one-off edition doesn't); then
 * the earliest (original art).
 *
 * One ISBN can stay in print for decades under new art, with a record for several of its
 * printings (Dune's paperback: 1990, 2010 and 2020). Those are one edition, as old as its first
 * printing, and its newest record leads: that is the cover the book has now.
 */
export function rankEditions(editions: Edition[], workTitle: string, lang: string, workCovers: WorkCovers) {
  const scored = editions.map((e) => ({ e, score: scoreEdition(e, workTitle, lang, workCovers), time: editionTime(e.publishDate) }));
  const lines = new Map<string, number>();
  for (const { e, score } of scored) {
    const line = publisherLine(e.publisher);
    if (score >= 0 && line) lines.set(line, (lines.get(line) ?? 0) + 1);
  }
  const lineSize = (e: Edition) => lines.get(publisherLine(e.publisher) ?? "") ?? 0;
  // Records of one ISBN stand together: where its first one is in the list, its printings, and
  // its publisher line (one publisher, however its name was typed each time).
  const isbns = new Map<string, { at: number; first: number; last: number; line: number }>();
  scored.forEach(({ e, score, time }, at) => {
    if (score < 0 || !e.isbn13) return;
    const known = isbns.get(e.isbn13) ?? { at, first: Infinity, last: -Infinity, line: 0 };
    isbns.set(e.isbn13, {
      at: known.at,
      first: Math.min(known.first, time),
      last: Number.isFinite(time) ? Math.max(known.last, time) : known.last,
      line: Math.max(known.line, lineSize(e)),
    });
  });
  const place = ({ e, score, time }: (typeof scored)[number], at: number) => {
    const isbn = score >= 0 && e.isbn13 ? isbns.get(e.isbn13) : undefined;
    if (!isbn) return { at, first: time, line: lineSize(e), isToday: false };
    return { ...isbn, isToday: time === isbn.last && isbn.last - isbn.first >= REPRINTED_MS };
  };
  const seen = new Set<number>();
  return scored
    .map((r, at) => ({ ...r, isbn: place(r, at) }))
    .filter(({ e }) => (seen.has(e.coverId) ? false : (seen.add(e.coverId), true)))
    .sort(
      (a, b) =>
        Number(b.score >= 0) - Number(a.score >= 0) ||
        readersOf(b.e) - readersOf(a.e) ||
        b.score - a.score ||
        b.isbn.line - a.isbn.line ||
        // Two undated ones (Infinity less Infinity) are a tie, like two of the same date.
        a.isbn.first - b.isbn.first ||
        a.isbn.at - b.isbn.at ||
        Number(b.isbn.isToday) - Number(a.isbn.isToday) ||
        a.time - b.time,
    );
}

/**
 * Whether a cover of this size is book-shaped. Books run about 2:3; a wraparound scan (front,
 * spine and back) or a square audiobook tile is wider than 4:5. Unknown sizes pass.
 */
export function isPortraitCover(size: { width: number; height: number } | null): boolean {
  if (!size || size.width <= 0 || size.height <= 0) return true;
  return size.width / size.height <= 0.8;
}

/** What Open Library knows about one cover picture. */
export interface CoverFacts {
  width: number;
  height: number;
  /** Where the picture was taken from, when that was noted. */
  source: string | null;
}

/**
 * Whether a cover is the Internet Archive's scan of a library's copy. Those are photographs of
 * a used book: dark, often with a barcode or a "Withdrawn from collection" sticker, or the
 * plain cloth under a lost jacket.
 */
export function isLibraryScan(facts: CoverFacts | null): boolean {
  if (!facts?.source) return false;
  try {
    return /(^|\.)archive\.org$/i.test(new URL(facts.source).hostname);
  } catch {
    return false;
  }
}

/** About as tall as the large picture Open Library serves (500), so nothing turns blurry. */
const CLEAN_MIN_HEIGHT = 450;

/** Whether a picture is too small to look sharp anywhere it is drawn big (a widget, the book page). */
export function isTinyCover(facts: CoverFacts | null): boolean {
  return !!facts && facts.height > 0 && facts.height < CLEAN_MIN_HEIGHT;
}

/** Narrower than this is a phone's screenshot (9:16 or taller), not a book's front. */
const CLEAN_MIN_SHAPE = 0.58;

/** Whether a cover can stand in for another: not a library scan, book-shaped, not tiny. */
export function isCleanCover(facts: CoverFacts | null): boolean {
  return (
    !!facts && facts.height >= CLEAN_MIN_HEIGHT && facts.width / facts.height >= CLEAN_MIN_SHAPE && isPortraitCover(facts) && !isLibraryScan(facts)
  );
}

/**
 * Other pictures of the same edition, best first: the main covers of the records that share
 * its ISBN (Open Library often has one book two or three times), then the extra pictures on
 * those records and its own. Only records that may be picked automatically count.
 */
export function sameEditionCovers(edition: Edition, ranked: { e: Edition; score: number }[]): number[] {
  const twins = edition.isbn13
    ? ranked.filter((r) => r.score >= 0 && r.e.isbn13 === edition.isbn13 && r.e.key !== edition.key).map((r) => r.e)
    : [];
  const ids = [...twins.map((e) => e.coverId), ...[edition, ...twins].flatMap((e) => e.otherCovers ?? [])];
  return [...new Set(ids)].filter((id) => id !== edition.coverId);
}

/**
 * Covers of the book's other editions that may be picked automatically, best first: where a
 * bigger copy of a tiny cover may be found. Publishers keep the same art from the hardcover to
 * the ebook, and Open Library often has only one of them in full size.
 */
export function otherEditionCovers(edition: Edition, ranked: { e: Edition; score: number }[]): number[] {
  const mine = new Set([edition.coverId, ...sameEditionCovers(edition, ranked)]);
  const ids = ranked.filter((r) => r.score >= 0 && r.e.key !== edition.key).flatMap((r) => [r.e.coverId, ...(r.e.otherCovers ?? [])]);
  return [...new Set(ids)].filter((id) => !mine.has(id));
}

/** The edition whose cover to use automatically, or null when none is safe to pick. */
export function pickEdition(editions: Edition[], workTitle: string, lang: string, workCovers: WorkCovers): Edition | null {
  const best = rankEditions(editions, workTitle, lang, workCovers)[0];
  if (best && best.score >= 0) return best.e;
  // No edition in the reader's language: the English one beats a random translation.
  return lang === "eng" ? null : pickEdition(editions, workTitle, "eng", workCovers);
}

/** The cover to use automatically, or null when no edition is safe to pick. */
export function pickCover(editions: Edition[], workTitle: string, lang: string, workCovers: WorkCovers): string | null {
  const e = pickEdition(editions, workTitle, lang, workCovers);
  return e ? coverUrlForId(e.coverId) : null;
}

/**
 * The title a reader should see: works are filed under their original title, so when the
 * work's title isn't in the reader's language, use the title of an edition that is.
 */
export function titleInLanguage(editions: Edition[], workTitle: string, lang: string): string | null {
  const inLang = editions.filter((e) => e.languages.includes(lang));
  if (!inLang.length) return null;
  // The most common title among those editions ("Roadside Picnic" over a one-off variant,
  // or over one English-labelled edition that kept the Russian title).
  const counts = new Map<string, { title: string; n: number }>();
  for (const e of inLang) {
    const key = titleKey(e.title);
    const entry = counts.get(key) ?? { title: e.title, n: 0 };
    entry.n += 1;
    counts.set(key, entry);
  }
  const top = [...counts.values()].sort((a, b) => b.n - a.n)[0];
  if (!titleKey(top.title) || titleKey(top.title) === titleKey(workTitle)) return null;
  return top.title;
}

/**
 * Every cover a reader can choose from: their language first (recommended pick on top),
 * then other languages and formats, so they can still pick anything that's theirs. `picked`
 * is the cover the app chose by itself, which leads the list when there is one.
 */
export function coverOptions(
  editions: Edition[],
  workTitle: string,
  lang: string,
  workCovers: WorkCovers,
  picked: Edition | null = null,
): CoverOption[] {
  const ranked = rankEditions(editions, workTitle, lang, workCovers);
  const others = ranked.filter((r) => r.e.coverId !== picked?.coverId);
  const good = [...(picked ? [picked] : []), ...others.filter((r) => r.score >= 0).map((r) => r.e)];
  const rest = others.filter((r) => r.score < 0).map((r) => r.e);
  return [...good, ...rest].slice(0, 60).map((e, i) => ({
    coverUrl: coverUrlForId(e.coverId),
    label:
      [
        e.publisher,
        e.publishDate && /\d{4}/.exec(e.publishDate)?.[0],
        e.format,
        // Hardcover's data, credited where it's shown.
        readersOf(e) ? `${formatCount(readersOf(e))} readers on Hardcover` : null,
      ]
        .filter(Boolean)
        .join(" · ") || e.title,
    language: e.languages[0] ?? null,
    recommended: i === 0 && good.length > 0,
  }));
}

/**
 * The title to show for a work in the reader's language: the best edition's title when that
 * edition is in their language and the work's own title is in another script or language.
 */
export function localTitle(workTitle: string, editionTitle: string | null): string {
  if (!editionTitle) return workTitle;
  return titleKey(editionTitle) === titleKey(workTitle) ? workTitle : editionTitle;
}

/**
 * Pick the cover and ISBN for one Open Library search result from the edition search
 * returned with it (`lang` makes that the best edition in the reader's language). Falls
 * back to the work's cover when the edition is an audiobook or in another language.
 */
export function searchResultEdition(
  doc: Record<string, unknown>,
  lang: string,
): { coverId: number | null; isbn13: string | null; title: string | null; subtitle: string | null } {
  const workCover = typeof doc.cover_i === "number" ? doc.cover_i : null;
  const ed = ((doc.editions as { docs?: unknown[] } | undefined)?.docs?.[0] ?? null) as Record<string, unknown> | null;
  if (!ed) return { coverId: workCover, isbn13: null, title: null, subtitle: null };
  const languages = Array.isArray(ed.language) ? ed.language.filter((l): l is string => typeof l === "string") : [];
  const publisher = Array.isArray(ed.publisher) ? str(ed.publisher[0]) : null;
  const usable = (!languages.length || languages.includes(lang)) && !AUDIO.test(publisher ?? "") && !LARGE_PRINT.test(publisher ?? "");
  const isbn = Array.isArray(ed.isbn)
    ? ed.isbn.find((i): i is string => typeof i === "string" && /^97[89]\d{10}$/.test(i)) ?? null
    : null;
  return {
    coverId: usable && typeof ed.cover_i === "number" ? ed.cover_i : workCover,
    isbn13: languages.includes(lang) ? isbn : null,
    // Works are filed under their original title ("Пикник на обочине"); a reader of the
    // English edition should see "Roadside Picnic".
    title: languages.includes(lang) ? str(ed.title) : null,
    subtitle: languages.includes(lang) ? str(ed.subtitle) : null,
  };
}
