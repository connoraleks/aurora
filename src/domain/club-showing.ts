/**
 * What a club shows people who aren't in it: the books up for vote, or up next. An owner or admin
 * (every member, once Club settings says so) shares a picture and a link; the link is an invite,
 * /join/CODE, that also shows the books, so someone sees what they'd vote on before they join. The
 * database decides who may share and what a code shows
 * (supabase/migrations/20270404000400_club_showing.sql); this module reads what it sends and holds
 * the words. Mirrored on iPhone in ios/Aurora/Domain/ClubShowing.swift.
 *
 * Never on the page or the picture: members' names, who suggested what, or how the vote is going.
 */

import type { ClubLook } from "./club-look";
import { genre, genreOf } from "./genres";
import { parseBook, type SpaceBook } from "./profile-space";
import { counted, listed, listedShort, possessive } from "./words";

export type ClubStage = "nominating" | "voting" | "up_next";

export interface ShownBook extends SpaceBook {
  /** "Mystery · 342 pages": what the catalog knows. "" when it knows neither. */
  facts: string;
}

export interface ClubShowing {
  stage: ClubStage;
  /** The open round's name ("February pick"). Null while no round is open. */
  roundTitle: string | null;
  /** Every book there is; `books` has the first twelve. */
  total: number;
  books: ShownBook[];
  /** Whether you may share it (only asked for a club you're in). */
  canShare: boolean;
}

const STAGES: readonly string[] = ["nominating", "voting", "up_next"] satisfies ClubStage[];

/** What the database sent, read carefully. Null: nothing to show (an ordinary invite, not your club). */
export function parseClubShowing(raw: unknown): ClubShowing | null {
  if (!raw || typeof raw !== "object") return null;
  const v = raw as Record<string, unknown>;
  if (typeof v.stage !== "string" || !STAGES.includes(v.stage)) return null;
  const books = (Array.isArray(v.books) ? v.books : []).flatMap((row) => {
    const book = parseBook(row);
    return book ? [{ ...book, facts: bookFacts(row as BookRow) }] : [];
  });
  return {
    stage: v.stage as ClubStage,
    roundTitle: typeof v.title === "string" ? v.title : null,
    total: Math.max(books.length, typeof v.total === "number" ? v.total : 0),
    books,
    canShare: v.can_share === true,
  };
}

type BookRow = { page_count?: number | null; subjects?: string[] | null; comic_kind?: string | null };

function bookFacts(book: BookRow): string {
  const kind = genre(genreOf({ book }) ?? "")?.label;
  return [kind, book.page_count ? counted(book.page_count, "page") : null].filter(Boolean).join(" · ");
}

/** Where the Share button sits: with the round while there is one, else on Up next. Nothing to show, no button. */
export function sharesOn(place: "vote" | "up_next", showing: ClubShowing | null): boolean {
  return !!showing?.canShare && showing.books.length > 0 && (showing.stage === "up_next") === (place === "up_next");
}

/** The page's heading, under the club's name. */
export function showingHeading(clubName: string, { stage }: Pick<ClubShowing, "stage">): string {
  if (stage === "voting") return "Vote on our next book";
  if (stage === "nominating") return "Help choose our next book";
  return `Up next for ${clubName}`;
}

/** The line under the heading. */
export function showingLine({ stage, roundTitle, total, books }: ClubShowing): string {
  if (stage === "voting") return `${roundTitle ?? "The vote"} is open now. Join to rank these.`;
  if (stage === "nominating") return total === 0 ? "Nothing suggested yet. Yours could be the first." : `${counted(total, "book")} so far. Add yours before voting opens.`;
  const [first, ...rest] = books.map((b) => b.title);
  if (!first) return "Nothing lined up yet.";
  return rest.length ? `${first} is next, then ${listedShort(rest)}.` : `${first} is next.`;
}

/** The button that joins, by what joining lets you do. */
export const SHOWING_JOIN: Record<ClubStage, string> = {
  voting: "Join and vote",
  nominating: "Join and suggest a book",
  up_next: "Join and read along",
};

/** The button for someone already in the club. */
export const SHOWING_OPEN: Record<ClubStage, string> = {
  voting: "Go to the vote",
  nominating: "Suggest a book",
  up_next: "Open club",
};

/** Where joining (or opening) lands: straight on the ballot while there's a round. */
export function showingPath(clubId: string, showing: Pick<ClubShowing, "stage"> | null): string {
  return showing && showing.stage !== "up_next" ? `/clubs/${clubId}/vote` : `/clubs/${clubId}`;
}

/** "3 more books you'll see when you join." Null when they're all listed. */
export function showingRest({ total, books }: Pick<ClubShowing, "total" | "books">): string | null {
  const left = total - books.length;
  return left > 0 ? `${counted(left, "more book", "more books")} once you join.` : null;
}

/** What a chat says beside the link. */
export function showingPreview(clubName: string, showing: ClubShowing): { title: string; description: string } {
  const titles = showing.books.map((b) => b.title);
  const few = titles.length === showing.total && titles.length <= 4;
  const some = few ? listed(titles, "or") : `${titles.slice(0, 2).join(", ")} and ${showing.total - 2} more`;
  if (showing.stage === "voting") {
    return { title: `Vote on ${possessive(clubName)} next book`, description: titles.length ? `${some}${few && titles.length > 1 ? "?" : "."} Join the club to vote.` : "Join the club to vote." };
  }
  if (showing.stage === "nominating") {
    return { title: `Help choose ${possessive(clubName)} next book`, description: `${showingLine(showing)} Join the club to suggest one.` };
  }
  return { title: `Up next for ${clubName}`, description: `${showingLine(showing)} Join the club to read along.` };
}

// ---------------------------------------------------------------------------
// Sharing it
// ---------------------------------------------------------------------------

export const CLUB_SHARE = {
  button: "Share",
  /** On the panel, before the buttons. */
  note: "The link shows these books and your club's name to anyone who has it, and lets them join. It never shows members' names, who suggested what, or how the vote is going. A link works for up to 30 days.",
  linkPrompt: "Or send only the link.",
  linkButton: "Share the link",
  /** Beside such a link in the admins' list of invite links. */
  listed: "Made with Share",
  problem: "The link couldn't be made. Check your connection and try again.",
  notAllowed: "Only the owner and admins can share this. An admin can let everyone in Club settings.",
} as const;

export const MEMBERS_SHARE = {
  title: "Sharing",
  body: "The owner and admins can share what the club is voting on, or what's up next, with a picture and a link. Anyone with the link can join. Switched on, every member can share it too. Switched off, links that members shared stop working.",
  label: "Let every member share",
  on: "Every member can share now.",
  off: "Only the owner and admins can share now. Links members shared have stopped working.",
  problem: "Couldn't save. Only the owner and admins can change this.",
} as const;

export function clubShareProblem(message: string | null | undefined): string {
  return message?.includes("club_share_not_allowed") ? CLUB_SHARE.notAllowed : CLUB_SHARE.problem;
}

// ---------------------------------------------------------------------------
// The picture
// ---------------------------------------------------------------------------

/** The most covers a picture has room for. */
export const SHOWING_COVERS = 8;

export interface ClubShowingCardData {
  clubName: string;
  look: ClubLook | null;
  title: string;
  books: { title: string; coverUrl: string | null }[];
  /** "and 3 more", under the covers. */
  more: string | null;
  /** At the foot: what to do, and where. */
  address: string;
}

const PICTURE_TITLES: Record<ClubStage, string> = { voting: "Help us pick our next book", nominating: "Help choose our next book", up_next: "Read with us next" };
const PICTURE_FEET: Record<ClubStage, string> = { voting: "Join and vote at bookworms.live", nominating: "Join and suggest one at bookworms.live", up_next: "Join us at bookworms.live" };

/** The picture, for the club's own members and for the preview a chat shows. Null with no books to show. */
export function clubShowingCard(clubName: string, look: ClubLook | null, showing: ClubShowing | null): ClubShowingCardData | null {
  if (!showing?.books.length) return null;
  const books = showing.books.slice(0, SHOWING_COVERS);
  const left = showing.total - books.length;
  return {
    clubName,
    look,
    title: PICTURE_TITLES[showing.stage],
    books: books.map((b) => ({ title: b.title, coverUrl: b.cover_url })),
    more: left > 0 ? `and ${left} more` : null,
    address: PICTURE_FEET[showing.stage],
  };
}

export const clubShowingAlt = (clubName: string, { stage }: Pick<ClubShowing, "stage">): string =>
  stage === "up_next" ? `What's up next for ${clubName}, on a picture to share` : `The books ${clubName} is choosing from, on a picture to share`;
