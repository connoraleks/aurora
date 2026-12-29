/**
 * Shelves worth sharing: a shelf's own page for whoever may open it, the cheers and replies on
 * it, books friends suggest for it, and copies friends keep. Pure TypeScript; the database's
 * side is supabase/migrations/20270408000200_shelves_worth_sharing.sql and the iPhone app's
 * ios/Aurora/Domain/SharedShelf.swift.
 */
import { percentText } from "@/domain/progress";
import { counted, firstName, formatCount } from "@/domain/words";

/** The longest reply under a shelf, note on a book, and reason for a suggestion (the database checks the same). */
export const SHELF_REPLY_MAX = 1000;
export const SHELF_NOTE_MAX = 280;

/** Books shown before "Show all" on a shelf's page. */
export const SHELF_BOOKS_SHOWN = 8;
/** Covers in a shared shelf's row in Activity (the database sends this many books). */
export const SHELF_FEED_COVERS = 5;

/**
 * Who a shelf shows to. "library": the same people as its owner's library. "link": anyone
 * who has its address, with or without an account, as well.
 */
export const SHELF_VISIBILITIES = ["library", "private", "link"] as const;
export type ShelfVisibility = (typeof SHELF_VISIBILITIES)[number];

/**
 * Who is looking: the owner; someone who can see the owner's library; someone signed in who
 * only has the link; someone without an account.
 */
export type ShelfViewer = "owner" | "friend" | "link" | "guest";

export interface ShelfPerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

export interface ShelfBook {
  /** The owner's copy, for the owner alone: what a note or a new order is saved against. */
  entry_id: string | null;
  book: { id: string; title: string; authors: string[]; cover_url: string | null };
  note: string | null;
  suggested_by: ShelfPerson | null;
  /** Your own copy of the same book (any edition); null when it isn't in your library. */
  mine: { status: string; percent: number } | null;
}

export interface ShelfReply {
  id: string;
  author: ShelfPerson;
  body: string;
  created_at: string;
}

export interface ShelfSuggestion {
  id: string;
  from: ShelfPerson | null;
  book: ShelfBook["book"];
  note: string | null;
  created_at: string;
}

/** A shelf as shelf_page and shelf_feed return it. */
export interface SharedShelf {
  id: string;
  name: string;
  description: string | null;
  numbered: boolean;
  visibility: ShelfVisibility;
  /** When it was posted to Activity; never told to someone who only has the link. */
  shared_at: string | null;
  owner: ShelfPerson;
  count: number;
  /** How many you've read, and how many aren't in your library; null on your own shelf and signed out. */
  my_read: number | null;
  missing: number | null;
  /** All of them on the shelf's page; the first five in Activity. */
  books: ShelfBook[];
  /** On a copy: whose shelf it was made from, and which while that one can still be opened. */
  copied_from: { owner: ShelfPerson | null; shelf: { id: string; name: string } | null } | null;
  viewer: ShelfViewer;
  cheers: { emoji: string; from_user: string }[];
  reply_count: number;
  last_reply: { author_id: string; author_name: string; body: string; created_at: string } | null;
  /** The page alone: the thread, whether you may add to it, and suggestions waiting. */
  replies: ShelfReply[];
  can_answer: boolean;
  suggestions: ShelfSuggestion[];
  /** The owner alone: how many friends saved a copy, and who did last. */
  copies: { count: number; latest_name: string | null } | null;
}

const VIEWERS: readonly string[] = ["owner", "friend", "link", "guest"];

/** Reads one shelf from the database's answer; null for anything that isn't one. */
export function parseSharedShelf(row: unknown): SharedShelf | null {
  if (!row || typeof row !== "object") return null;
  const s = row as Partial<SharedShelf>;
  if (!s.id || !s.name || !s.owner?.id || !VIEWERS.includes(s.viewer ?? "")) return null;
  const books = (Array.isArray(s.books) ? s.books : []).filter((b) => b?.book?.id);
  return {
    id: s.id,
    name: s.name,
    description: s.description ?? null,
    numbered: s.numbered === true,
    visibility: (SHELF_VISIBILITIES as readonly string[]).includes(s.visibility ?? "") ? (s.visibility as ShelfVisibility) : "library",
    shared_at: s.shared_at ?? null,
    owner: s.owner,
    count: Number(s.count ?? books.length),
    my_read: s.my_read == null ? null : Number(s.my_read),
    missing: s.missing == null ? null : Number(s.missing),
    books: books.map((b) => ({
      entry_id: b.entry_id ?? null,
      book: { ...b.book, authors: b.book.authors ?? [], cover_url: b.book.cover_url ?? null },
      note: b.note ?? null,
      suggested_by: b.suggested_by?.id ? b.suggested_by : null,
      mine: b.mine ? { status: b.mine.status, percent: Number(b.mine.percent ?? 0) } : null,
    })),
    copied_from: s.copied_from ? { owner: s.copied_from.owner?.id ? s.copied_from.owner : null, shelf: s.copied_from.shelf?.id ? s.copied_from.shelf : null } : null,
    viewer: s.viewer as ShelfViewer,
    cheers: s.cheers ?? [],
    reply_count: Number(s.reply_count ?? 0),
    last_reply: s.last_reply ?? null,
    replies: (Array.isArray(s.replies) ? s.replies : []).filter((r) => r?.author?.id),
    can_answer: s.can_answer === true,
    suggestions: (Array.isArray(s.suggestions) ? s.suggestions : []).filter((x) => x?.book?.id),
    copies: s.copies ? { count: Number(s.copies.count ?? 0), latest_name: s.copies.latest_name ?? null } : null,
  };
}

export function parseSharedShelves(rows: unknown): SharedShelf[] {
  if (!Array.isArray(rows)) return [];
  return rows.flatMap((row) => {
    const s = parseSharedShelf(row);
    return s ? [s] : [];
  });
}

/** A shelf's own address, the same on the website, in the app and in a link sent anywhere. */
export const shelfPath = (id: string): string => `/shelves/${id}`;

const SHELF_PATH = /^\/shelves\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/?$/i;

/** The shelf an address opens, or null for any other address. */
export function shelfIdFromPath(pathname: string): string | null {
  return SHELF_PATH.exec(pathname)?.[1].toLowerCase() ?? null;
}

/** Under the title: "12 books · numbered". */
export function shelfFacts(shelf: Pick<SharedShelf, "count" | "numbered">): string {
  return [counted(shelf.count, "book"), shelf.numbered && "numbered"].filter(Boolean).join(" · ");
}

/** "You've read 7 of 12", for someone else's shelf; null on your own, signed out, or with nothing on it. */
export function shelfProgressText(shelf: Pick<SharedShelf, "count" | "my_read">): string | null {
  if (shelf.my_read == null || shelf.count <= 0) return null;
  if (shelf.my_read >= shelf.count) return shelf.count === 1 ? "You've read it" : `You've read all ${formatCount(shelf.count)}`;
  return `You've read ${formatCount(shelf.my_read)} of ${formatCount(shelf.count)}`;
}

/** In Activity, under the covers: "12 books · you've read 7". */
export function shelfFeedFacts(shelf: Pick<SharedShelf, "count" | "my_read">): string {
  const read = shelf.my_read && shelf.my_read > 0 ? (shelf.my_read >= shelf.count ? "you've read them all" : `you've read ${formatCount(shelf.my_read)}`) : null;
  return [counted(shelf.count, "book"), read].filter(Boolean).join(" · ");
}

/** "+7" after the covers in Activity; null when every book is showing. */
export function shelfMoreCovers(shelf: Pick<SharedShelf, "count" | "books">): string | null {
  const more = shelf.count - shelf.books.length;
  return more > 0 ? `+${formatCount(more)}` : null;
}

/** "Add 4 to Want to read"; null when there's nothing to add (or it's yours, or you're signed out). */
export function addMissingLabel(missing: number | null): string | null {
  if (!missing || missing <= 0) return null;
  return missing === 1 ? "Add 1 to Want to read" : `Add ${formatCount(missing)} to Want to read`;
}

/** After the tap: what went onto Want to read. */
export function addedMissingText(added: number): string {
  if (added <= 0) return "They're all in your library already.";
  return added === 1 ? "Added 1 book to Want to read." : `Added ${formatCount(added)} books to Want to read.`;
}

/** Beside a book on somebody else's shelf: where it stands in your own library; null = "Add". */
export function shelfMark(mine: ShelfBook["mine"]): string | null {
  if (!mine) return null;
  switch (mine.status) {
    case "finished":
      return "Read";
    case "reading":
      return `Reading, ${percentText(mine.percent)}`;
    case "did_not_finish":
      return "Set aside";
    default:
      return "On your list";
  }
}

/** The pill in the Sharing card, and the three choices behind it. */
export const SHELF_VISIBILITY_LABEL: Record<ShelfVisibility, { label: string; hint: string }> = {
  library: { label: "Same as my library", hint: "Whoever can see your library can open this shelf." },
  private: { label: "Only me", hint: "Nobody else can open it, and it can't be shared." },
  link: { label: "Anyone with the link", hint: "It also opens without an account: its name, your notes and the books. Never a private book." },
};

/**
 * What the pill says for "the same as my library": who that is, from Settings > Privacy
 * (`shelf_visibility` there: everyone, friends and clubmates, friends, only me).
 */
export function libraryAudience(setting: string | null | undefined): string {
  switch (setting) {
    case "everyone":
      return "Everyone on Book Worms";
    case "friends":
      return "Friends";
    case "only_me":
      return "Only me";
    default:
      return "Friends and clubmates";
  }
}

/** The line under the share buttons once a shelf is shared: "Shared Dec 27. 4 cheers, 2 replies, and Maya saved a copy." */
export function sharedStatusText(shelf: Pick<SharedShelf, "shared_at" | "cheers" | "reply_count" | "copies">, day: (iso: string) => string): string | null {
  if (!shelf.shared_at) return null;
  const copies = shelf.copies?.count ?? 0;
  const saved =
    copies <= 0 ? null : copies === 1 ? `${firstName(shelf.copies?.latest_name ?? "A friend")} saved a copy` : `${formatCount(copies)} friends saved a copy`;
  const parts = [shelf.cheers.length > 0 && counted(shelf.cheers.length, "cheer"), shelf.reply_count > 0 && counted(shelf.reply_count, "reply", "replies"), saved].filter(
    (p): p is string => Boolean(p),
  );
  const tail = parts.length === 0 ? "" : parts.length === 1 ? ` ${sentence(parts[0])}.` : ` ${sentence(`${parts.slice(0, -1).join(", ")}, and ${parts[parts.length - 1]}`)}.`;
  return `Shared ${day(shelf.shared_at)}.${tail}`;
}

const sentence = (text: string): string => text.charAt(0).toUpperCase() + text.slice(1);

/** Under a copy's title: "Saved from Priya's shelf". */
export function copiedFromText(from: NonNullable<SharedShelf["copied_from"]>): string {
  return from.owner ? `Saved from ${firstName(from.owner.display_name)}'s shelf` : "Saved from a friend's shelf";
}

/** The message a shelf goes to one friend with; the link opens the shelf in the app. */
export function shelfMessage(name: string, url: string): string {
  return `My shelf "${name}": ${url}`;
}

/** What to say when a shelf wouldn't share, from the database's error. */
export function shareShelfError(message: string | undefined): string {
  if (message?.includes("shelf_empty")) return "Put a book on the shelf first. A private book doesn't count.";
  if (message?.includes("shelf_private")) return "A shelf only you can see can't be shared. Change who can see it first.";
  return "Couldn't share the shelf. Try again.";
}

/** What to say when a reply under a shelf didn't go up. */
export function shelfReplyError(message: string | undefined): string {
  if (message?.includes("shelf_reply_rate_limit")) return "You've written a lot of replies today. Try again tomorrow.";
  if (message?.includes("shelf not found")) return "That shelf isn't there anymore.";
  if (message?.includes("shelf_replies_body_length")) return `Replies can be ${formatCount(SHELF_REPLY_MAX)} characters at most.`;
  return "Couldn't post your reply. Try again.";
}

/** What to say when a suggestion didn't go through. */
export function suggestionError(message: string | undefined, ownerFirstName: string): string {
  if (message?.includes("shelf_suggestions_once")) return `You've suggested that one already. ${ownerFirstName} decides whether it goes on.`;
  if (message?.includes("shelf_suggestion_on_shelf")) return "That book is on the shelf already.";
  if (message?.includes("shelf_suggestion_rate_limit")) return "You've made a lot of suggestions today. Try again tomorrow.";
  if (message?.includes("shelf_suggestion_full")) return `${ownerFirstName} has a lot of suggestions to look at. Try again later.`;
  if (message?.includes("shelf_suggestions_note")) return `Keep the reason under ${SHELF_NOTE_MAX} characters.`;
  if (message?.includes("shelf not found")) return "That shelf isn't there anymore.";
  return "Couldn't send your suggestion. Try again.";
}
