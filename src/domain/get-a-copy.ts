/**
 * "Get a copy" on the book page: where a book can be had as a file the reader owns and can
 * open in Book Worms. Free public-domain editions first, then stores that sell without DRM.
 *
 * No store tells apps which of its books are DRM-free, so the card only says a copy will
 * work where that is certain (free editions, stores that never lock files) or likely (a
 * publisher that sells without DRM), and says "check the store" everywhere else.
 *
 * The iPhone app shows exactly what the website's API returns, so stores and wording can
 * change here without an app release. It hides the groups marked `purchase` outside the
 * US App Store, where Apple doesn't allow links to other places to buy digital books.
 */

/** What the catalog knows about where a book comes from (books.publishers and the id columns). */
export interface BookSources {
  publishers: string[];
  gutenbergId: string | null;
  standardEbooksId: string | null;
  librivoxId: string | null;
}

export const NO_SOURCES: BookSources = { publishers: [], gutenbergId: null, standardEbooksId: null, librivoxId: null };

export type CopyTag = "free" | "drm_free" | "usually_drm_free" | "check";

export interface CopyNote {
  tone: "good" | "warn";
  /** The bold opening words, when the note has them. */
  lead: string | null;
  text: string;
  /** True when the note is about buying. The iPhone app hides these with the shops. */
  purchase: boolean;
}

export interface CopyLink {
  id: string;
  name: string;
  /** One or two letters shown in the store's tile; no store logos. */
  monogram: string;
  detail: string;
  url: string;
  tag: CopyTag;
  tagLabel: string;
}

export interface CopyGroup {
  key: "free" | "ebook" | "audiobook";
  title: string;
  /** True when the links lead to a shop. The iPhone app hides these outside the US App Store. */
  purchase: boolean;
  note: CopyNote | null;
  links: CopyLink[];
}

export interface FreeEbook {
  source: "standard_ebooks" | "gutenberg";
  name: string;
  pageUrl: string;
  /** The EPUB file itself, fetched straight from the source by the reader's own device. */
  downloadUrl: string;
}

export interface GetACopy {
  note: CopyNote | null;
  freeEbook: FreeEbook | null;
  groups: CopyGroup[];
  /** A free ebook exists, so the shops sit behind "Buy another edition". */
  foldPurchases: boolean;
  /** Shown under the shops: how a bought file gets into the app. */
  purchaseFootnote: string;
}

// ---------------------------------------------------------------------------
// Ids
// ---------------------------------------------------------------------------

const NUMERIC_ID = /^[1-9]\d{0,8}$/;
const STANDARD_EBOOKS_ID = /^[a-z0-9_-]+(?:\/[a-z0-9_-]+){1,3}$/;

const isNumericId = (value: unknown): value is string => typeof value === "string" && NUMERIC_ID.test(value);

export const isStandardEbooksId = (value: unknown): value is string =>
  typeof value === "string" && value.length <= 200 && STANDARD_EBOOKS_ID.test(value);

/** Works collect an id per edition; the lowest number is the oldest, usual edition. */
function lowestId(values: unknown): string | null {
  if (!Array.isArray(values)) return null;
  const ids = values.filter(isNumericId).sort((a, b) => Number(a) - Number(b));
  return ids[0] ?? null;
}

function names(values: unknown): string[] {
  if (!Array.isArray(values)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const value of values) {
    if (typeof value !== "string") continue;
    const name = value.trim().slice(0, 120);
    const key = name.toLowerCase();
    if (!name || seen.has(key)) continue;
    seen.add(key);
    out.push(name);
  }
  return out;
}

/** A work published by more houses than this is a classic; its list says nothing about one copy. */
const MAX_WORK_PUBLISHERS = 40;

/**
 * Reads one Open Library search result (asked for with `editions.publisher` and the `id_*`
 * fields). Publishers are the matched edition's when the search was by ISBN, else everyone
 * who has published the work, unless that list is too long to mean anything.
 */
export function sourcesFromOpenLibrary(doc: unknown): BookSources {
  if (!doc || typeof doc !== "object") return NO_SOURCES;
  const d = doc as Record<string, unknown>;
  const edition = (d.editions as { docs?: { publisher?: unknown }[] } | undefined)?.docs?.[0];
  const editionPublishers = names(edition?.publisher);
  const workPublishers = names(d.publisher);
  const standardEbooks = Array.isArray(d.id_standard_ebooks) ? d.id_standard_ebooks.find(isStandardEbooksId) : undefined;
  return {
    publishers: editionPublishers.length > 0 ? editionPublishers : workPublishers.length <= MAX_WORK_PUBLISHERS ? workPublishers : [],
    gutenbergId: lowestId(d.id_project_gutenberg),
    standardEbooksId: standardEbooks ?? null,
    librivoxId: lowestId(d.id_librivox),
  };
}

// ---------------------------------------------------------------------------
// Titles
// ---------------------------------------------------------------------------

const titleKey = (title: string) =>
  title
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/\s*[([].*$/, "")
    .replace(/\s*:.*$/, "")
    .replace(/&/g, " and ")
    .replace(/[^a-z0-9]+/g, " ")
    .trim()
    .replace(/^(the|a|an) /, "");

/** The same book by title, ignoring subtitles, series notes, case and punctuation. */
export function sameTitle(a: string, b: string): boolean {
  const x = titleKey(a);
  const y = titleKey(b);
  return x.length > 0 && x === y;
}

/** What to type into a store's search box for this book: the main title and the first author. */
export function storeQuery(title: string, authors: readonly string[]): string {
  let main = title.replace(/\s*[([][^)\]]*[)\]]\s*$/g, "").trim();
  const colon = main.indexOf(": ");
  if (colon >= 3) main = main.slice(0, colon);
  const author = (authors[0] ?? "").replace(/\s*\(.*\)\s*$/, "").trim();
  return [main || title.trim(), author].filter(Boolean).join(" ").replace(/\s+/g, " ").slice(0, 160);
}

// ---------------------------------------------------------------------------
// Publishers that sell without DRM
// ---------------------------------------------------------------------------

/**
 * Publishers whose ebooks carry no DRM at the stores below. Kept short on purpose: a wrong
 * entry sends a reader to buy a file they can't open. Tor (2012 announcement, still its
 * policy) and Baen. Matched on the whole name, so "Editor" or "Storey" never match "Tor".
 */
const DRM_FREE_PUBLISHERS: { name: string; names: ReadonlySet<string> }[] = [
  {
    name: "Tor",
    names: new Set([
      "tor",
      "tor books",
      "tor fantasy",
      "tor science fiction",
      "tor teen",
      "tor nightfire",
      "nightfire",
      "tor com",
      "tordotcom",
      "tor publishing group",
      "tor uk",
      "tor forge",
      "forge",
      "forge books",
      "tom doherty associates",
    ]),
  },
  { name: "Baen", names: new Set(["baen", "baen books", "baen publishing enterprises"]) },
];

const publisherKeys = (publisher: string) =>
  publisher
    .toLowerCase()
    // "Tor: Tom Doherty Associates", "Tor / Forge", "A Tor Book"
    .split(/[:;/|]| - /)
    .flatMap((part) => {
      const key = part
        .replace(/[^a-z0-9]+/g, " ")
        .trim()
        .replace(/^an? /, "")
        .replace(/ (llc|inc|ltd|limited)$/, "")
        .trim();
      return key.endsWith(" book") ? [key, key.slice(0, -5)] : [key];
    });

/** The DRM-free publisher among these, by the name readers know it ("Tor"), or null. */
export function drmFreePublisher(publishers: readonly string[]): string | null {
  for (const publisher of publishers) {
    const keys = publisherKeys(publisher);
    for (const known of DRM_FREE_PUBLISHERS) {
      if (keys.some((key) => known.names.has(key))) return known.name;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// The card
// ---------------------------------------------------------------------------

const TAG_LABEL: Record<CopyTag, string> = {
  free: "Free",
  drm_free: "DRM-free",
  usually_drm_free: "Usually DRM-free",
  check: "Check store",
};

const link = (id: string, name: string, monogram: string, detail: string, url: string, tag: CopyTag): CopyLink => ({
  id,
  name,
  monogram,
  detail,
  url,
  tag,
  tagLabel: TAG_LABEL[tag],
});

export const standardEbooksPage = (id: string) => `https://standardebooks.org/ebooks/${id}`;
/** The "compatible epub" on a Standard Ebooks page: its path with the slashes as underscores. */
export const standardEbooksEpub = (id: string) => `${standardEbooksPage(id)}/downloads/${id.replaceAll("/", "_")}.epub`;
export const gutenbergPage = (id: string) => `https://www.gutenberg.org/ebooks/${id}`;
export const gutenbergEpub = (id: string) => `${gutenbergPage(id)}.epub3.images`;
export const librivoxPage = (id: string) => `https://librivox.org/${id}`;

/** The only places the iPhone app will download a free ebook from. */
export const FREE_EBOOK_HOSTS = ["standardebooks.org", "www.gutenberg.org"] as const;

/** "DRM-free" with a hyphen that doesn't break, so a narrow row never ends a line on "DRM-". */
const DRM_FREE = "DRM\u2011free";

const UNSURE_NOTE: CopyNote = {
  tone: "warn",
  lead: null,
  purchase: true,
  text: "Many ebooks are locked to the store's app. Look for “DRM-free” on the store page before buying if you want to read it here.",
};

export const PURCHASE_FOOTNOTE =
  "Bought an ebook? Download the file on your iPhone and choose Open in Book Worms. Book Worms doesn't sell books; you buy from the store.";

/**
 * Everything the card shows for one book. Comics get no card: none of these stores sell
 * them as files. Returns null when there's nothing to offer.
 */
export function getACopy(book: { title: string; authors: readonly string[]; isComic?: boolean }, sources: BookSources): GetACopy | null {
  if (book.isComic || !book.title.trim()) return null;
  const q = encodeURIComponent(storeQuery(book.title, book.authors));

  const standardEbooks = isStandardEbooksId(sources.standardEbooksId) ? sources.standardEbooksId : null;
  const gutenberg = isNumericId(sources.gutenbergId) ? sources.gutenbergId : null;
  const librivox = isNumericId(sources.librivoxId) ? sources.librivoxId : null;

  const freeEbook: FreeEbook | null = standardEbooks
    ? { source: "standard_ebooks", name: "Standard Ebooks", pageUrl: standardEbooksPage(standardEbooks), downloadUrl: standardEbooksEpub(standardEbooks) }
    : gutenberg
      ? { source: "gutenberg", name: "Project Gutenberg", pageUrl: gutenbergPage(gutenberg), downloadUrl: gutenbergEpub(gutenberg) }
      : null;

  const freeLinks: CopyLink[] = [];
  if (standardEbooks && gutenberg) {
    freeLinks.push(link("gutenberg", "Project Gutenberg", "PG", "Ebook · plainer edition", gutenbergPage(gutenberg), "free"));
  }
  if (librivox) freeLinks.push(link("librivox", "LibriVox", "LV", "Audiobook · read by volunteers", librivoxPage(librivox), "free"));

  // A free edition means the book is out of copyright: whoever else prints it doesn't matter.
  const publisher = freeEbook ? null : drmFreePublisher(sources.publishers);
  const ebookTag: CopyTag = publisher ? "usually_drm_free" : "check";

  const ebooks: CopyGroup = {
    key: "ebook",
    title: "Ebook",
    purchase: true,
    note: publisher || freeEbook ? null : UNSURE_NOTE,
    links: [
      link("bookshop", "Bookshop.org", "B", "Supports local bookshops", `https://bookshop.org/search?keywords=${q}`, ebookTag),
      link("kobo", "Kobo", "K", publisher ? "Download the EPUB after buying" : "Biggest catalogue", `https://www.kobo.com/search?query=${q}`, ebookTag),
      link("ebooks_com", "eBooks.com", "e", `Labels ${DRM_FREE} clearly`, `https://www.ebooks.com/en-us/searchapp/searchresults.net?term=${q}`, ebookTag),
    ],
  };
  const audiobooks: CopyGroup = {
    key: "audiobook",
    title: "Audiobook",
    purchase: true,
    note: null,
    links: [link("libro_fm", "Libro.fm", "L", `Every audiobook is ${DRM_FREE}`, `https://libro.fm/search?q=${q}`, "drm_free")],
  };
  const free: CopyGroup = { key: "free", title: freeEbook ? "Also free" : "Free", purchase: false, note: null, links: freeLinks };

  const note: CopyNote | null = freeEbook
    ? { tone: "good", lead: "Free to read.", text: "This book is in the public domain in the US.", purchase: false }
    : publisher
      ? {
          tone: "good",
          lead: "Usually works in Book Worms.",
          purchase: true,
          text: `${publisher} sells its ebooks without DRM. Check the store page says DRM-free before you buy.`,
        }
      : null;

  return {
    note,
    freeEbook,
    // When we can vouch for the ebook, it leads; otherwise the audiobook, which we can vouch for.
    groups: [...(freeLinks.length > 0 ? [free] : []), ...(publisher || freeEbook ? [ebooks, audiobooks] : [audiobooks, ebooks])],
    foldPurchases: freeEbook !== null,
    purchaseFootnote: PURCHASE_FOOTNOTE,
  };
}
