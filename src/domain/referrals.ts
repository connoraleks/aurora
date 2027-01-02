/**
 * Referral codes on the "Get a copy" card. When a reader buys through one of the store
 * links, the store pays Book Worms a small commission; the reader pays the same price.
 *
 * Every code is optional and lives in the website's environment, so a store switches on
 * the day its program approves us, with no app release. A store with no code keeps its
 * plain link. Codes never decide which store comes first, and links carry no reader ids.
 *
 * The iPhone app gets the same card from the API. Two limits there:
 * - Amazon only pays for links inside an app it has approved ("Approved Mobile
 *   Application"), so Kindle and Audible stay plain in the app until
 *   REFERRAL_AMAZON_IN_APP is set.
 * - Outside the US App Store the app hides the shops and the note that discloses the
 *   commission, so codes go on app links only when the app says it is on the US store.
 */

export interface ReferralIds {
  /** Bookshop.org affiliate id (the number in bookshop.org/a/<id>/<isbn>). */
  bookshop: string | null;
  /** Rakuten Advertising publisher id and Kobo's advertiser id (mid) there. */
  koboRakutenId: string | null;
  koboRakutenMid: string | null;
  /** Awin publisher id, for Libro.fm. */
  libroFmAwin: string | null;
  /** Apple Services Performance Partners affiliate token. */
  appleBooks: string | null;
  /** Amazon Associates tracking id (ends in -20 in the US), for Kindle and Audible. */
  amazon: string | null;
  /** Amazon has approved the iPhone app for Associates links. */
  amazonInApp: boolean;
}

export const NO_REFERRALS: ReferralIds = {
  bookshop: null,
  koboRakutenId: null,
  koboRakutenMid: null,
  libroFmAwin: null,
  appleBooks: null,
  amazon: null,
  amazonInApp: false,
};

/** Where the card is being shown. */
export interface ReferralContext {
  ids: ReferralIds;
  /** "web" for the website; "app_us" for the iPhone app on the US App Store; "app" for any other app request. */
  surface: "web" | "app_us" | "app";
}

/** Libro.fm's advertiser id on Awin (Libro.fm US). */
export const LIBRO_FM_AWIN_MID = "25361";

const ID_PATTERNS = {
  bookshop: /^\d{1,10}$/,
  koboRakutenId: /^[A-Za-z0-9*._/-]{6,32}$/,
  koboRakutenMid: /^\d{1,10}$/,
  libroFmAwin: /^\d{1,12}$/,
  appleBooks: /^[A-Za-z0-9_-]{4,40}$/,
  amazon: /^[A-Za-z0-9_-]{2,60}$/,
} as const;

const valid = (pattern: RegExp, value: string | undefined): string | null => {
  const v = value?.trim();
  return v && pattern.test(v) ? v : null;
};

/** Reads the codes from the environment. A value that doesn't look like its program's id is ignored. */
export function referralIdsFrom(env: Record<string, string | undefined>): ReferralIds {
  return {
    bookshop: valid(ID_PATTERNS.bookshop, env.REFERRAL_BOOKSHOP_ID),
    koboRakutenId: valid(ID_PATTERNS.koboRakutenId, env.REFERRAL_KOBO_RAKUTEN_ID),
    koboRakutenMid: valid(ID_PATTERNS.koboRakutenMid, env.REFERRAL_KOBO_RAKUTEN_MID),
    libroFmAwin: valid(ID_PATTERNS.libroFmAwin, env.REFERRAL_LIBRO_FM_AWIN_ID),
    appleBooks: valid(ID_PATTERNS.appleBooks, env.REFERRAL_APPLE_BOOKS_TOKEN),
    amazon: valid(ID_PATTERNS.amazon, env.REFERRAL_AMAZON_TAG),
    amazonInApp: env.REFERRAL_AMAZON_IN_APP?.trim().toLowerCase() === "true",
  };
}

const ISBN13 = /^97[89]\d{10}$/;

/**
 * One edition's own page at Bookshop.org. It documents no address for links without a code; this one
 * opens exactly that edition (tried 2027-01-02). `/p/books/-/<isbn>` opens another book.
 */
export const bookshopPage = (isbn13: string) => `https://bookshop.org/book/${isbn13}`;

/**
 * The referral version of one store link, or null to keep the plain link. `query` is the
 * already-encoded title and author the store searches use; `isbn13` is the catalog's.
 */
export function referralUrl(
  storeId: string,
  url: string,
  context: ReferralContext,
  book: { query: string; isbn13?: string | null },
): string | null {
  const { ids, surface } = context;
  if (surface === "app") return null;
  const enc = encodeURIComponent;
  switch (storeId) {
    case "bookshop":
      // Bookshop tags book pages, not searches, so it needs the book's ISBN.
      return ids.bookshop && book.isbn13 && ISBN13.test(book.isbn13) ? `https://bookshop.org/a/${ids.bookshop}/${book.isbn13}` : null;
    case "kobo":
      return ids.koboRakutenId && ids.koboRakutenMid
        ? `https://click.linksynergy.com/deeplink?id=${enc(ids.koboRakutenId)}&mid=${ids.koboRakutenMid}&murl=${enc(url)}`
        : null;
    case "libro_fm":
      return ids.libroFmAwin
        ? `https://www.awin1.com/cread.php?awinmid=${LIBRO_FM_AWIN_MID}&awinaffid=${ids.libroFmAwin}&ued=${enc(url)}`
        : null;
    case "apple_books":
      return ids.appleBooks ? `${url}${url.includes("?") ? "&" : "?"}at=${enc(ids.appleBooks)}` : null;
    case "kindle":
    case "audible": {
      if (!ids.amazon || (surface === "app_us" && !ids.amazonInApp)) return null;
      // Audible's referrals run through Amazon Associates, which pays on amazon.com's Audible store.
      return storeId === "kindle"
        ? `${url}&tag=${enc(ids.amazon)}`
        : `https://www.amazon.com/s?k=${book.query}&i=audible&tag=${enc(ids.amazon)}`;
    }
    default:
      return null;
  }
}

/** A quiet line under one store's row: a way to join that store, for readers who don't use it yet. */
export interface StoreOffer {
  /** The words of the link itself. */
  label: string;
  /** What the reader should know before following it. */
  detail: string;
  url: string;
}

/**
 * Audible's sign-up page on Amazon, which pays for a new membership far more than for a book.
 * It has to be this address: Amazon pays only for sign-ups through the pages in its bounty
 * table (Associates help, "Commission Income Statement"). The words promise no price, trial or
 * offer: Amazon keeps changing them (a free trial, then $0.99 a month), and its rules want ended
 * promotions taken down. Someone signed in who already has Audible sees an empty page there.
 */
export const AUDIBLE_SIGN_UP = "https://www.amazon.com/hz/audible/arya/mlp";

/** The sign-up line for a store, only where its links earn. Null for every other store. */
export function referralOffer(storeId: string, { ids, surface }: ReferralContext): StoreOffer | null {
  if (storeId !== "audible" || !ids.amazon) return null;
  if (surface !== "web" && !(surface === "app_us" && ids.amazonInApp)) return null;
  return {
    label: "New to Audible? See its plans",
    detail: "Plans renew until you cancel",
    url: `${AUDIBLE_SIGN_UP}?tag=${encodeURIComponent(ids.amazon)}`,
  };
}

/** Shown under the shops whenever at least one of their links carries a code. */
export const REFERRAL_DISCLOSURE = "Book Worms may earn a small commission if you buy or sign up through these links. The price is the same for you.";

/** The sentence Amazon's Associates agreement (section 5) asks for, word for word. */
export const AMAZON_DISCLOSURE = "As an Amazon Associate I earn from qualifying purchases.";

/** The note for a card whose links to these stores carry codes, or null when none do. */
export function referralDisclosure(storeIds: readonly string[]): string | null {
  if (storeIds.length === 0) return null;
  const amazon = storeIds.includes("kindle") || storeIds.includes("audible");
  return amazon ? `${REFERRAL_DISCLOSURE} ${AMAZON_DISCLOSURE}` : REFERRAL_DISCLOSURE;
}
