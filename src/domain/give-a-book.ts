/**
 * "Give to a friend": the ways to buy a book for a friend who has it on their want-to-read
 * list. Reached only from the menu on that friend's bookcase, so nobody is asked to buy
 * anything they weren't already looking at.
 *
 * Each choice opens a store that knows how to send a gift, and says where its gift option is.
 * Nobody is told: not the friend, and nothing is saved.
 *
 * The iPhone app shows exactly what the website's API returns
 * (GET /api/v1/books/:id/gift?to=username), so stores and wording can change here without an
 * app release.
 */

import { storeQuery, storeSearch } from "./get-a-copy";
import { bookshopPage, referralDisclosure, referralUrl, type ReferralContext } from "./referrals";

export interface GiftChoice {
  /** The store's id, as on the "Get a copy" card. */
  id: "bookshop" | "libro_fm" | "kindle";
  /** What the friend gets: "Print book". */
  kind: string;
  store: string;
  monogram: string;
  /** Where the store's gift option is. */
  detail: string;
  url: string;
  /** The link carries a referral code, so the store may pay a commission on it. */
  referral: boolean;
}

export interface BookGift {
  choices: GiftChoice[];
  /** Shown under the choices: who knows, who sells, and the commission when a link carries a code. */
  footnote: string;
}

export interface GiftBook {
  title: string;
  authors: readonly string[];
  isbn13?: string | null;
  comic_kind?: string | null;
}

/** Whether a friend's book gets "Give to …": one they want to read. Comics have no store here, as in "Get a copy". */
export function canGive(entry: { status: string; book: { comic_kind?: string | null } }): boolean {
  return entry.status === "want_to_read" && !entry.book.comic_kind;
}

const PRINT_BOOK = { id: "bookshop", kind: "Print book", store: "Bookshop.org", monogram: "B", detail: "Your message is printed on the packing slip" } as const;

export function giftChoices(book: GiftBook, firstName: string, referrals: ReferralContext): BookGift {
  const query = encodeURIComponent(storeQuery(book.title, book.authors));
  const choice = (id: GiftChoice["id"], kind: string, store: string, monogram: string, detail: string): GiftChoice => {
    const plain = storeSearch[id](query);
    const tagged = referralUrl(id, plain, referrals, { query, isbn13: book.isbn13 });
    return { id, kind, store, monogram, detail, url: tagged ?? plain, referral: tagged !== null };
  };
  const choices = [
    choice(PRINT_BOOK.id, PRINT_BOOK.kind, PRINT_BOOK.store, PRINT_BOOK.monogram, PRINT_BOOK.detail),
    choice("libro_fm", "Audiobook", "Libro.fm", "L", "Choose “Send as gift” and pick the day it's emailed"),
    choice("kindle", "Ebook", "Kindle", "Ki", `Choose “Buy for others” and enter ${firstName}'s email`),
  ];
  return { choices, footnote: footnote(choices, firstName) };
}

/** Only the printed book, by the ISBN of one edition: what the Android app gives. No choices without one. */
export function printGift(isbn13: string | null, firstName: string, referrals: ReferralContext): BookGift {
  const choices: GiftChoice[] = [];
  if (isbn13) {
    const plain = bookshopPage(isbn13);
    const tagged = referralUrl(PRINT_BOOK.id, plain, referrals, { query: "", isbn13 });
    choices.push({ ...PRINT_BOOK, url: tagged ?? plain, referral: tagged !== null });
  }
  return { choices, footnote: footnote(choices, firstName) };
}

function footnote(choices: readonly GiftChoice[], firstName: string): string {
  const disclosure = referralDisclosure(choices.filter((c) => c.referral).map((c) => c.id));
  return [`${firstName} isn't told you looked. You buy from the store.`, disclosure].filter(Boolean).join(" ");
}
