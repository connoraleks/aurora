/**
 * "Get a copy" on the book page: where a book can be had as a file the reader owns and can
 * open in Book Worms. Free public-domain editions first, then the apps that lend books with a
 * library card (Libby, hoopla), then stores that sell without DRM,
 * then the big stores most people already use (Kindle, Audible, Apple Books), plainly marked
 * as locked to their own apps.
 *
 * No store tells apps which of its books are DRM-free, so the card only says a copy will
 * work where that is certain (free editions, stores that never lock files) or likely (a
 * publisher that sells without DRM), and says "check the store" everywhere else.
 *
 * The iPhone app shows exactly what the website's API returns, so stores and wording can
 * change here without an app release. It hides the groups marked `purchase` outside the
 * US App Store, where Apple doesn't allow links to other places to buy digital books.
 */

import { bookshopPage, referralDisclosure, referralOffer, referralUrl, type ReferralContext, type StoreOffer } from "./referrals";

/** What the catalog knows about where a book comes from (books.publishers and the id columns). */
export interface BookSources {
  publishers: string[];
  gutenbergId: string | null;
  standardEbooksId: string | null;
  librivoxId: string | null;
  /** The ebook's id on Apple Books (books.apple_books_id), found through Apple's own search. */
  appleBooksId: string | null;
}

export const NO_SOURCES: BookSources = { publishers: [], gutenbergId: null, standardEbooksId: null, librivoxId: null, appleBooksId: null };

export type CopyTag = "free" | "library" | "drm_free" | "usually_drm_free" | "check" | "locked" | "print";

/** Green for a copy that will open here, amber for "check first", grey for a plain fact. */
export type CopyTone = "good" | "warn" | "plain";

export interface CopyNote {
  tone: CopyTone;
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
  tagTone: CopyTone;
  /**
   * Apple's own store. The iPhone app may show this link on every App Store, where the
   * other shops only show on the US one.
   */
  allowedEverywhere: boolean;
  /** The link carries a referral code, so the store may pay a commission on it. */
  referral?: boolean;
  /** A way to join the store, shown small under its row. The iPhone app doesn't show this yet. */
  offer?: StoreOffer;
}

export interface CopyGroup {
  key: "free" | "library" | "print" | "ebook" | "audiobook" | "apps";
  title: string;
  /** True when the links lead to a shop. The iPhone app hides these outside the US App Store. */
  purchase: boolean;
  note: CopyNote | null;
  links: CopyLink[];
  /** Said under this group alone. Only the print book has one. */
  footnote?: string;
}

/**
 * An ebook the iPhone app downloads in one tap, through Project Gutenberg's catalog for reading
 * apps (OPDS). Gutenberg lets an app do that when it says who it is and asks no more than a
 * person browsing would (https://gutenberg.org/policy/terms_of_use.html). A link anywhere else
 * goes to a book's page, never its file (https://gutenberg.org/policy/linking.html).
 *
 * Standard Ebooks can't be this: since December 2026 it answers a direct link to a file with its
 * donation page, and keeps its app catalog for supporters. It is a link to the book's page.
 */
export interface FreeEbook {
  source: "gutenberg";
  name: string;
  pageUrl: string;
  /** The book's entry in the catalog, which says where its EPUB is. Read by the reader's own device. */
  catalogUrl: string;
}

export interface GetACopy {
  note: CopyNote | null;
  /** Only for an app that asked with `catalogDownloads`; the website links to pages instead. */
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
    appleBooksId: null,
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
  const query = [main || title.trim(), author].filter(Boolean).join(" ").replace(/\s+/g, " ");
  // By character, not UTF-16 unit: cutting an emoji in half would make encodeURIComponent throw.
  return Array.from(query).slice(0, 160).join("");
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
  library: "Library card",
  drm_free: "DRM-free",
  usually_drm_free: "Usually DRM-free",
  check: "Check store",
  locked: "Has DRM",
  print: "Buy",
};

const TAG_TONE: Record<CopyTag, CopyTone> = {
  free: "good",
  // Free to borrow, but only in the library's own app: not a copy that opens here.
  library: "plain",
  drm_free: "good",
  usually_drm_free: "good",
  check: "warn",
  locked: "plain",
  print: "plain",
};

const link = (id: string, name: string, monogram: string, detail: string, url: string, tag: CopyTag, allowedEverywhere = false): CopyLink => ({
  id,
  name,
  monogram,
  detail,
  url,
  tag,
  tagLabel: TAG_LABEL[tag],
  tagTone: TAG_TONE[tag],
  allowedEverywhere,
});

export const standardEbooksPage = (id: string) => `https://standardebooks.org/ebooks/${id}`;
export const gutenbergPage = (id: string) => `https://www.gutenberg.org/ebooks/${id}`;
/** The book's entry in Gutenberg's catalog for reading apps. They expect to replace this XML catalog with a JSON one in 2027. */
export const gutenbergCatalogEntry = (id: string) => `${gutenbergPage(id)}.opds`;
export const librivoxPage = (id: string) => `https://librivox.org/${id}`;
export const appleBooksPage = (id: string) => `https://books.apple.com/us/book/id${id}`;

const APPLE_ID = /^[1-9]\d{0,14}$/;

const plain = (text: string) =>
  text
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();

/** The Apple search that finds a book's ebook: https://itunes.apple.com/search with these parameters. */
export const appleBooksSearch = (title: string, authors: readonly string[]) =>
  `https://itunes.apple.com/search?term=${encodeURIComponent(storeQuery(title, authors))}&media=ebook&entity=ebook&country=us&limit=8`;

/**
 * Picks this book out of Apple's search results: the first ebook with the same title whose
 * author line has our author's surname. Apple Books has no search page to link to, so a
 * book gets an Apple Books link only when this finds it.
 */
export function appleBooksIdFrom(json: unknown, book: { title: string; authors: readonly string[] }): string | null {
  const results = (json as { results?: unknown } | null)?.results;
  if (!Array.isArray(results)) return null;
  const surname = plain(book.authors[0] ?? "").split(" ").pop() ?? "";
  for (const result of results) {
    if (!result || typeof result !== "object") continue;
    const r = result as Record<string, unknown>;
    const id = typeof r.trackId === "number" ? String(r.trackId) : typeof r.trackId === "string" ? r.trackId : "";
    if (!APPLE_ID.test(id) || typeof r.trackName !== "string" || !sameTitle(r.trackName, book.title)) continue;
    if (surname && !plain(typeof r.artistName === "string" ? r.artistName : "").split(" ").includes(surname)) continue;
    return id;
  }
  return null;
}

/** LibriVox's own list of its audiobooks (https://librivox.org/api/info): every one whose title starts like this book's. */
export const librivoxSearch = (title: string) =>
  `https://librivox.org/api/feed/audiobooks?title=${encodeURIComponent(`^${mainTitle(title)}`)}&format=json&limit=50&fields=%7Bid,title,language,authors%7D`;

/** The title without its subtitle or its "The": LibriVox writes "Frankenstein, or The Modern Prometheus" and "Time Machine". */
const mainTitle = (title: string) => title.replace(/\s*[([].*$/, "").split(/[:;]|, or,? /i)[0].replace(/^(the|a|an) /i, "").trim();

/**
 * Picks this book's reading out of LibriVox's answer: in English, by our author (surname and the
 * first letter of the first name, as LibriVox writes names out in full), one reader or several
 * before a dramatic reading, and the oldest of those, which is the usual one. Open Library knows
 * only some of LibriVox's books, so this fills in the rest.
 */
export function librivoxIdFrom(json: unknown, book: { title: string; authors: readonly string[] }): string | null {
  const books = (json as { books?: unknown } | null)?.books;
  const author = plain(book.authors[0] ?? "").split(" ").filter(Boolean);
  if (!Array.isArray(books) || author.length === 0) return null;
  const surname = author[author.length - 1];
  const found = books.flatMap((entry) => {
    if (!entry || typeof entry !== "object") return [];
    const b = entry as Record<string, unknown>;
    const id = typeof b.id === "number" ? String(b.id) : b.id;
    if (!isNumericId(id) || typeof b.title !== "string" || b.language !== "English") return [];
    if (!sameTitle(mainTitle(b.title), mainTitle(book.title))) return [];
    const wrote = (Array.isArray(b.authors) ? b.authors : []).some((a: { first_name?: unknown; last_name?: unknown } | null) => {
      const last = plain(typeof a?.last_name === "string" ? a.last_name : "").split(" ").pop();
      return last === surname && plain(typeof a?.first_name === "string" ? a.first_name : "").charAt(0) === author[0].charAt(0);
    });
    return wrote ? [{ id, dramatic: /dramatic|abridged/i.test(b.title) }] : [];
  });
  found.sort((a, b) => Number(a.dramatic) - Number(b.dramatic) || Number(a.id) - Number(b.id));
  return found[0]?.id ?? null;
}

/** Each store's search for a book, given its title and author already encoded (`storeQuery`). */
export const storeSearch = {
  bookshop: (q: string) => `https://bookshop.org/search?keywords=${q}`,
  kobo: (q: string) => `https://www.kobo.com/search?query=${q}`,
  ebooks_com: (q: string) => `https://www.ebooks.com/en-us/searchapp/searchresults.net?term=${q}`,
  libro_fm: (q: string) => `https://libro.fm/search?q=${q}`,
  kindle: (q: string) => `https://www.amazon.com/s?k=${q}&i=digital-text`,
  audible: (q: string) => `https://www.audible.com/search?keywords=${q}`,
} as const;

/**
 * Where public libraries lend ebooks and audiobooks, each opened at its search for the book in
 * the browser. We don't know the reader's library or whether it has the book. Libby's own search
 * address needs the library's code (libbyapp.com/search/<library>/...), so its row searches
 * OverDrive's site, the company behind Libby, which covers every library. Exact Libby links
 * need a key from OverDrive (its Title Link API), and OverDrive doesn't allow Libby inside
 * another app's web view.
 */
export const librarySearch = {
  libby: (q: string) => `https://www.overdrive.com/search?q=${q}`,
  hoopla: (q: string) => `https://www.hoopladigital.com/search?q=${q}`,
} as const;

/** "DRM-free" with a hyphen that doesn't break, so a narrow row never ends a line on "DRM-". */
const DRM_FREE = "DRM\u2011free";

const UNSURE_NOTE: CopyNote = {
  tone: "warn",
  lead: null,
  purchase: true,
  text: "Many ebooks are locked to the store's app. Look for “DRM-free” on the store page before buying if you want to read it here.",
};

const LOCKED_NOTE: CopyNote = {
  tone: "plain",
  lead: null,
  purchase: true,
  text: "These stores lock books to their own apps, so they won't open in Book Worms. Read or listen there and log your progress here.",
};

const LIBRARY_NOTE: CopyNote = {
  tone: "plain",
  lead: null,
  purchase: false,
  text: "Read or listen in the library's app and log your progress here.",
};

const YOU_BUY_FROM_THE_STORE = "Book Worms doesn't sell books; you buy from the store.";

export const PURCHASE_FOOTNOTE =
  `Bought a ${DRM_FREE} ebook? Download the file on your iPhone, then import it with the + in your Library. ${YOU_BUY_FROM_THE_STORE}`;

/**
 * The printed book, at one shop and by its ISBN (`findPrintIsbn`). The Android app shows this and no
 * other shop: Google Play leaves things that are posted to you alone.
 */
export function printGroup(isbn13: string, referrals: ReferralContext): CopyGroup {
  const plainLink = link("bookshop", "Bookshop.org", "B", "Supports local bookshops", bookshopPage(isbn13), "print");
  const tagged = referralUrl(plainLink.id, plainLink.url, referrals, { query: "", isbn13 });
  return {
    key: "print",
    title: "Print book",
    purchase: true,
    note: null,
    links: [tagged ? { ...plainLink, url: tagged, referral: true } : plainLink],
    footnote: [YOU_BUY_FROM_THE_STORE, referralDisclosure(tagged ? [plainLink.id] : [])].filter(Boolean).join(" "),
  };
}

/**
 * Everything the card shows for one book. Comics get no card: none of these stores sell
 * them as files. Returns null for a comic or a book without a title.
 */
export function getACopy(
  book: { title: string; authors: readonly string[]; isComic?: boolean; isbn13?: string | null },
  sources: BookSources,
  referrals?: ReferralContext,
  /** The reader's app can download through Gutenberg's catalog (iPhone builds after 1.3). */
  { catalogDownloads = false, printIsbn = null }: { catalogDownloads?: boolean; /** A printed edition, for an app that shows it. */ printIsbn?: string | null } = {},
): GetACopy | null {
  if (book.isComic || !book.title.trim()) return null;
  const q = encodeURIComponent(storeQuery(book.title, book.authors));

  const standardEbooks = isStandardEbooksId(sources.standardEbooksId) ? sources.standardEbooksId : null;
  const gutenberg = isNumericId(sources.gutenbergId) ? sources.gutenbergId : null;
  const librivox = isNumericId(sources.librivoxId) ? sources.librivoxId : null;
  const appleBooks = typeof sources.appleBooksId === "string" && APPLE_ID.test(sources.appleBooksId) ? sources.appleBooksId : null;

  const freeEbook: FreeEbook | null =
    catalogDownloads && gutenberg
      ? { source: "gutenberg", name: "Project Gutenberg", pageUrl: gutenbergPage(gutenberg), catalogUrl: gutenbergCatalogEntry(gutenberg) }
      : null;
  const freeToRead = standardEbooks !== null || gutenberg !== null;

  const freeLinks: CopyLink[] = [];
  if (standardEbooks) {
    const detail = gutenberg ? "Ebook · nicer edition" : "Ebook · download the EPUB there";
    freeLinks.push(link("standard_ebooks", "Standard Ebooks", "SE", detail, standardEbooksPage(standardEbooks), "free"));
  }
  if (gutenberg && !freeEbook) {
    const detail = standardEbooks ? "Ebook · plainer edition" : "Ebook · download the EPUB there";
    freeLinks.push(link("gutenberg", "Project Gutenberg", "PG", detail, gutenbergPage(gutenberg), "free"));
  }
  if (librivox) freeLinks.push(link("librivox", "LibriVox", "LV", "Audiobook · read by volunteers", librivoxPage(librivox), "free"));

  // A free edition means the book is out of copyright: whoever else prints it doesn't matter.
  const publisher = freeToRead ? null : drmFreePublisher(sources.publishers);
  const ebookTag: CopyTag = publisher ? "usually_drm_free" : "check";

  const ebooks: CopyGroup = {
    key: "ebook",
    title: "Ebook",
    purchase: true,
    note: publisher || freeToRead ? null : UNSURE_NOTE,
    links: [
      link("bookshop", "Bookshop.org", "B", "Supports local bookshops", storeSearch.bookshop(q), ebookTag),
      link("kobo", "Kobo", "K", publisher ? "Download the EPUB after buying" : "Biggest catalog", storeSearch.kobo(q), ebookTag),
      link("ebooks_com", "eBooks.com", "e", `Labels ${DRM_FREE} clearly`, storeSearch.ebooks_com(q), ebookTag),
    ],
  };
  const audiobooks: CopyGroup = {
    key: "audiobook",
    title: "Audiobook",
    purchase: true,
    note: null,
    links: [link("libro_fm", "Libro.fm", "L", `Every audiobook is ${DRM_FREE}`, storeSearch.libro_fm(q), "drm_free")],
  };
  // Where most people already buy. Their books only open in their own apps, and say so.
  const apps: CopyGroup = {
    key: "apps",
    title: "Popular stores",
    purchase: true,
    note: LOCKED_NOTE,
    links: [
      link("kindle", "Kindle", "Ki", "Read in the Kindle app", storeSearch.kindle(q), "locked"),
      link("audible", "Audible", "Au", "Listen in the Audible app", storeSearch.audible(q), "locked"),
      ...(appleBooks ? [link("apple_books", "Apple Books", "AB", "Read in Apple Books", appleBooksPage(appleBooks), "locked", true)] : []),
    ],
  };
  const free: CopyGroup = { key: "free", title: freeEbook ? "Also free" : "Free", purchase: false, note: null, links: freeLinks };

  // Borrowing isn't buying, so the iPhone app shows these on every App Store.
  const library: CopyGroup = {
    key: "library",
    title: "Borrow from your library",
    purchase: false,
    note: LIBRARY_NOTE,
    links: [
      link("libby", "Libby", "Li", "Searches OverDrive's site", librarySearch.libby(q), "library"),
      link("hoopla", "hoopla", "h", "If your library offers hoopla", librarySearch.hoopla(q), "library"),
    ],
  };

  const note: CopyNote | null = freeToRead
    ? {
        tone: "good",
        lead: "Free to read.",
        // Project Gutenberg also has a few books that are still in copyright, so its number proves less.
        text: standardEbooks ? "This book is in the public domain in the US." : "Project Gutenberg has this book as a free ebook.",
        purchase: false,
      }
    : publisher
      ? {
          tone: "good",
          lead: "Usually works in Book Worms.",
          purchase: true,
          text: `${publisher} sells its ebooks without DRM. Check the store page says DRM-free before you buy.`,
        }
      : null;

  // When we can vouch for the ebook, it leads; otherwise the audiobook, which we can vouch for.
  // Referral codes never change this order.
  let groups = [...(freeLinks.length > 0 ? [free] : []), library, ...(publisher || freeToRead ? [ebooks, audiobooks] : [audiobooks, ebooks]), apps];
  const earning: string[] = [];
  if (referrals) {
    groups = groups.map((group) =>
      group.purchase
        ? {
            ...group,
            links: group.links.map((l) => {
              const url = referralUrl(l.id, l.url, referrals, { query: q, isbn13: book.isbn13 });
              if (!url) return l;
              earning.push(l.id);
              const offer = referralOffer(l.id, referrals);
              return { ...l, url, referral: true, ...(offer ? { offer } : {}) };
            }),
          }
        : group,
    );
  }

  if (printIsbn && referrals) groups = groups.flatMap((group) => (group === library ? [group, printGroup(printIsbn, referrals)] : [group]));

  const disclosure = referralDisclosure(earning);
  return {
    note,
    freeEbook,
    groups,
    foldPurchases: freeToRead,
    purchaseFootnote: disclosure ? `${PURCHASE_FOOTNOTE} ${disclosure}` : PURCHASE_FOOTNOTE,
  };
}
