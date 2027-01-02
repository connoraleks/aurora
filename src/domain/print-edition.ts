/**
 * Which edition of a book a shop for printed books is asked for. Android shows one shop row,
 * "Print book" at Bookshop.org: Google Play lets an app lead to things that are posted to you,
 * and doesn't settle links to ebooks and audiobooks.
 *
 * The catalog's own ISBN won't do. It's often an ebook's or an audiobook's, or a British or
 * Canadian edition's, which Bookshop.org, an American shop, has no page for. So the edition is
 * picked from all that Open Library lists for the work: on paper, in English, and sold in the US.
 * (Of sixteen well-known books tried on 2027-01-02, the page was there for the American editions
 * and missing for the British and Canadian ones.)
 */

import { toIsbn13 } from "./book-search";
import { sameTitle } from "./get-a-copy";

const PRINT = /\b(hard ?(cover|back|bound)|paper ?back|soft ?(cover|back|bound)|pbk|hbk|mass market|library binding|board book|large print)\b/i;
const NOT_PRINT = /e-?book|e-?pub|kindle|electronic|digital|online|audi[ob]|sound recording|\bcds?\b|mp3|cassette|download/i;
/** On paper, but not what most people mean: for a library, a box of several or a signed one. */
const SPECIAL = /large print|harperluxe|diversified|library binding|turtleback|thorndike|center point|box(ed)? set|signed|deluxe|collector/i;
/** Shortened for children, or a book to go with it. Every edition of a children's book says so too. */
const OTHER = /young readers|children|\bkids\b|adapted|\babridged|study guide|workbook|journal/i;

/** Printed by Amazon, one at a time, and sold by nobody else. They often name no publisher. Most ISBNs that start with 979-8 are its own. */
const AMAZON_ONLY = /independently published|createspace|not identified|unknown/i;
const AMAZON_ISBN = /^9798(3[3-9]|4[1-9]|[5-7])/;

/** Older ones are seldom sold new. */
const YEARS = 25;

const AMERICAN = /\b(USA|U\.S\.A?\.?|United States|New York|Boston|San Francisco|Chicago|Philadelphia|Los Angeles|Seattle|Nashville|Minneapolis|N\.?Y\.?)\b/i;
const ABROAD = /\b(London|Great Britain|United Kingdom|England|Scotland|Edinburgh|Dublin|Ireland|Canada|Toronto|Australia|Sydney|Melbourne|India|New Delhi|New Zealand|Auckland|South Africa|UK|U\.K\.)\b/i;
/** How libraries write it: every part of Britain ends in a "k", and of Canada in a "c". */
const ABROAD_COUNTRY = /^(..[kc]|at|ie|ii|nz|sa)$/;
/** Houses that say where they are by their name. British companies are "Limited" or "Plc". */
const ABROAD_HOUSE = /\b(UK|Canada|Australia|India|Limited|Ltd|Plc|Gollancz|Faber|Pan Macmillan|Picador UK|Orion|Hodder|Headline|Hamish Hamilton|Jonathan Cape|Allen & Unwin|Orbit UK|Transworld)\b/i;
/**
 * The start of the ISBNs of the big houses that publish in English outside the US, whoever Open
 * Library says published them: "Bloomsbury Publishing" is in London as 978-1-5266 and in New York as 978-1-63557.
 */
const ABROAD_ISBN = new RegExp(
  `^978(${[
    // HarperCollins, Random House, Penguin, Pan Macmillan, Hachette, Faber, Bloomsbury and Simon & Schuster in Britain.
    "000", "009", "01410", "01419", "0224", "0241", "0297", "0330", "0340", "0349", "0356", "0434", "0552", "0571", "0575", "05930[0-7]", "0701", "0718", "07475", "07481", "07499", "07515",
    "07528", "07553", "08575", "1035", "13985", "13987", "13996", "13997", "14055", "14072", "14087", "14088", "14091", "1444", "14472", "14481", "14711", "14721", "14722", "14732", "14735", "14746",
    "15098", "15266", "15290", "15291", "15293", "15294", "15299", "178", "180", "183", "184", "185", "191[0-5]",
    // Canada.
    "03456[0-9]", "038566", "038567", "038568", "038569", "0676", "07352[3-47-9]", "07704", "07710", "14434",
    // Australia.
    "174", "176", "192[0-5]",
  ].join("|")})`,
);

/** An edition on paper that may be asked for. */
export interface PrintEdition {
  isbn: string;
  title: string;
  /** Open Library says it's an American one. Without this nobody knows. */
  american: boolean;
  /** How far it is from what most people mean: 0 is an ordinary one. */
  special: number;
  /** It says how it's bound. Large print often doesn't, and nothing else gives that away. */
  described: boolean;
  /** How many of the two that list what can be bought and lent have it: a bookseller, and a library. What only Amazon lists is often a small reprint. */
  known: number;
  year: number;
}

/** Whether that's a book on paper. What doesn't say isn't. */
export const isPrintFormat = (format: string | null): boolean => format !== null && PRINT.test(format) && !NOT_PRINT.test(format);

const list = (value: unknown): unknown[] => (Array.isArray(value) ? value : []);
const words = (values: unknown): string[] => list(values).filter((value): value is string => typeof value === "string" && value.trim() !== "");
const keys = (values: unknown): string[] => list(values).flatMap((value) => ((key) => (typeof key === "string" ? [key] : []))((value as { key?: unknown } | null)?.key));

/** The editions of `https://openlibrary.org/works/<id>/editions.json` that are on paper, in English, and not known to be sold elsewhere. */
export function printEditions(json: unknown): PrintEdition[] {
  const entries = list((json as { entries?: unknown } | null | undefined)?.entries).filter((entry): entry is Record<string, unknown> => typeof entry === "object" && entry !== null);
  // What one record says about an ISBN holds for the others with it: many leave it out.
  const not = new Set<string>();
  const found = new Map<string, PrintEdition>();
  for (const entry of entries) {
    const text = (key: string) => (typeof entry[key] === "string" ? (entry[key] as string) : "");
    const isbn = words(entry.isbn_13).map(toIsbn13).find((number) => number !== null);
    const [format, title, country] = [text("physical_format"), text("title"), text("publish_country")];
    const [publishers, places] = [words(entry.publishers).join("; "), words(entry.publish_places).join("; ")];
    if (!isbn) continue;
    // One that somebody gave away or scanned was a thing. Few of those say how they're bound.
    const sources = words(entry.source_records);
    const handled = sources.some((source) => /^(promise:bwb_|ia:)/.test(source));
    const abroad = ABROAD_ISBN.test(isbn) || ABROAD_HOUSE.test(publishers) || ((ABROAD.test(places) || ABROAD_COUNTRY.test(country.trim())) && !AMERICAN.test(places));
    if (abroad) not.add(isbn);
    if (format ? !isPrintFormat(format) : !handled || NOT_PRINT.test(`${title} ${publishers}`)) {
      if (NOT_PRINT.test(format)) not.add(isbn);
      continue;
    }
    const languages = keys(entry.languages);
    // 978-0, 978-1 and 979-8 are given out where books are in English.
    if (!/^(9780|9781|9798)/.test(isbn) || (languages.length > 0 && !languages.includes("/languages/eng"))) continue;
    if (abroad || AMAZON_ISBN.test(isbn) || AMAZON_ONLY.test(publishers)) continue;
    const before = found.get(isbn);
    found.set(isbn, {
      isbn, title: before?.title ?? title,
      // Libraries write an American state as two letters and a "u": "nyu".
      american: before?.american || AMERICAN.test(places) || /^[a-z]{2}u$/.test(country),
      special: Math.max(before?.special ?? 0, 2 * Number(SPECIAL.test(`${format} ${title} ${publishers}`)) + Number(OTHER.test(`${format} ${title} ${publishers}`))),
      described: before?.described || format !== "",
      known: Math.max(before?.known ?? 0, Number(sources.some((source) => /^(promise:)?bwb/.test(source))) + Number(sources.some((source) => /^(marc|ia):/.test(source)))),
      year: Math.max(before?.year ?? 0, Number(/\b(1[5-9]|20)\d\d\b/.exec(text("publish_date"))?.[0] ?? 0)),
    });
  }
  return [...found.values()].filter((edition) => !not.has(edition.isbn));
}

/** The ISBN to ask a shop for, or null when none of these will do. `isbn13` is the one the catalog has. */
export function printIsbn(book: { title: string; isbn13: string | null }, editions: readonly PrintEdition[], thisYear: number): string | null {
  const own = (edition: PrintEdition) => edition.isbn === book.isbn13;
  return editions
    .filter((edition) => sameTitle(edition.title, book.title) && edition.year >= thisYear - YEARS)
    .toSorted((a, b) => a.special - b.special || Number(own(b)) - Number(own(a)) || Number(b.known > 0) - Number(a.known > 0) || Number(b.described) - Number(a.described) || b.known - a.known || Number(b.american) - Number(a.american) || b.year - a.year)[0]?.isbn ?? null;
}

/** The work an edition belongs to, of `https://openlibrary.org/api/books?bibkeys=ISBN:<isbn>&format=json&jscmd=details`, which is `{}` for one it doesn't know. */
export function workOfIsbn(json: unknown, isbn: string): string | null {
  const details = (json as Record<string, { details?: { works?: unknown } } | undefined> | null | undefined)?.[`ISBN:${isbn}`]?.details;
  return keys(details?.works).map((key) => /^\/works\/(OL\d+W)$/.exec(key)?.[1]).find((id) => id !== undefined) ?? null;
}
