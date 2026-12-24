/**
 * The page friends can open without an account: a small version of a reader's page, at the
 * address printed on their library card. Off until the reader switches it on, and closed while
 * their reading is set to "Only me". The database decides what is on it (public.public_page):
 * their name, photo, bookplate, portrait headline, Top 8, what they're reading and their latest
 * books with stars; never a private book, a date, a review, a quote or a friend's words.
 * The wording is mirrored on iPhone in ios/Aurora/Domain/PublicPage.swift.
 */

import { parseBookplate, type Bookplate } from "./bookplate";
import { parseBook, parseSpace, type ProfileSpace, type SpaceBook } from "./profile-space";
import { hasPortrait, parsePortrait, portraitHeadline } from "./reader-portrait";
import { LIBRARY_CARD_COVERS, type LibraryCardData } from "./share-card";

/** The switch, on the library card and in Settings → Privacy. */
export const PUBLIC_PAGE_LABEL = "Let anyone open my page";
export const PUBLIC_PAGE_HINT =
  "People without an account can open your page from its link. They see your name, photo, bookplate, Top 8, what you're reading and your latest books with your ratings. They never see private books, reviews, quotes, dates or friends.";
export const PUBLIC_PAGE_ONLY_ME = "Your reading is set to Only me, so your page stays closed to everyone else.";

/** Under the switch: what it does, or why it can't do it now. */
export function publicPageHint(shelfVisibility: string): string {
  return shelfVisibility === "only_me" ? PUBLIC_PAGE_ONLY_ME : PUBLIC_PAGE_HINT;
}

export interface ReadingBook extends SpaceBook {
  /** Whole percent, rounded down like every percent in the app. */
  percent: number;
}
export interface FinishedBook extends SpaceBook {
  /** 1 to 10 (half stars), or null when not rated. */
  rating: number | null;
}

export interface PublicPage {
  username: string;
  name: string;
  avatarUrl: string | null;
  bookplate: Bookplate | null;
  /** The year they joined. */
  since: number;
  /** Books finished, all time. */
  books: number;
  /** "Night-owl fantasy reader", once there's a portrait. */
  headline: string | null;
  /** Their theme, Top 8 and theme book, for the backdrop. */
  space: ProfileSpace;
  reading: ReadingBook[];
  finished: FinishedBook[];
  /** The reader keeps their dates to themselves: `finished` is their best rated, not their latest. */
  datesHidden: boolean;
}

const object = (v: unknown): Record<string, unknown> | null => (v && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : null);
const whole = (v: unknown): number => (typeof v === "number" && Number.isFinite(v) && v > 0 ? Math.floor(v) : 0);

function books<T>(raw: unknown, read: (row: Record<string, unknown>) => T): (SpaceBook & T)[] {
  return (Array.isArray(raw) ? raw : []).flatMap((row) => {
    const book = parseBook(row);
    return book ? [{ ...book, ...read(row as Record<string, unknown>) }] : [];
  });
}

/** What public_page() sent, read carefully. Null: the page is closed, or nobody has that name. */
export function parsePublicPage(raw: unknown): PublicPage | null {
  const p = object(raw);
  if (!p || typeof p.username !== "string" || typeof p.name !== "string") return null;
  const portrait = parsePortrait(p.portrait);
  return {
    username: p.username,
    name: p.name,
    avatarUrl: typeof p.avatar_url === "string" ? p.avatar_url : null,
    bookplate: parseBookplate(p.bookplate),
    since: whole(p.since),
    books: whole(p.books),
    headline: hasPortrait(portrait) ? portraitHeadline(portrait) : null,
    space: parseSpace({ theme: p.theme, theme_book: p.theme_book, top_books: p.top_books, shows_books: true }),
    reading: books(p.reading, (r) => ({ percent: Math.min(100, whole(r.percent)) })),
    finished: books(p.finished, (r) => ({ rating: whole(r.rating) || null })),
    datesHidden: p.dates_hidden === true,
  };
}

/** Over the finished books. */
export function finishedHeading(page: Pick<PublicPage, "datesHidden">): string {
  return page.datesHidden ? "Books they rated highest" : "Latest books";
}

/** The page as its reader's library card, for the picture a chat shows beside the link. */
export function publicLibraryCard(page: PublicPage): LibraryCardData {
  return {
    name: page.name,
    username: page.username,
    since: page.since,
    headline: page.headline,
    books: page.books,
    favorites: page.space.top_books.slice(0, LIBRARY_CARD_COVERS).map((b) => ({ title: b.title, coverUrl: b.cover_url })),
  };
}

const PERSON_PATH = /^\/people\/([a-z0-9_]{3,24})\/?$/i;

/** The username when a path is somebody's page ("/people/sam"), else null. */
export function usernameFromPath(pathname: string): string | null {
  return PERSON_PATH.exec(pathname)?.[1].toLowerCase() ?? null;
}
