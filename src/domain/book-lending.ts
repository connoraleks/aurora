/**
 * Lending book files in a club, from a member's own iCloud. Each member who shares a book adds one
 * copy. The database says who may open what (supabase/migrations/20270405000200_book_file_lending.sql,
 * 20270405000400_one_copy_each.sql); this is what the website says about it. The iPhone app says the same (ios/Aurora/Domain/BookLending.swift),
 * and the tests on both sides use the same cases. Books are opened on the iPhone, so what decides
 * whether one may be opened is there. Pure TypeScript.
 *
 * Paper books friends lend each other are another thing: src/domain/lending.ts.
 */

import type { ClubFile, FileFormat, FileReader, SharedBook } from "./book-lending-answers";
import { dayKey, shortDay } from "./days";
import { listedShort } from "./words";

/** How long a book can be asked for offline. */
export const OFFLINE_DAYS = [1, 3, 7] as const;

export const BOOK_LENDING_COPY = {
  note: "Each member who shares this adds a copy, and one copy is one open book. It opens straight from its owner's iCloud and isn't kept on your device. If they open it themselves, yours closes.",
  myNote: "Each member who shares this adds a copy, and one copy is one open book. You always get in: opening yours closes whoever is reading it.",
  /** On the website, which can't open one. */
  openIt: "Books you borrow open in the iPhone app.",
  /** Where the library's own note stands, when the club lends. */
  libraryNote: "Your own copies open from your own storage. The club only sees the books you share here.",
  stopDetail: "Anyone reading it from you is closed, and saved copies go the next time that phone is online.",
} as const;

const day = (instant: string, timeZone: string) => shortDay(dayKey(instant, timeZone));

export const formatName = (format: FileFormat): string => ({ ebook: "Ebook", comic: "Comic", audiobook: "Audiobook" })[format];
export const daysText = (days: number): string => (days === 1 ? "1 day" : `${days} days`);

/** "Sage has this open", "You have it offline until Jan 3". */
export function readerText(reader: FileReader, me: string, timeZone: string): string {
  const who = reader.user_id === me ? "You have" : `${reader.name ?? "Someone"} has`;
  if (!reader.offline_until) return `${who} this open`;
  return `${who} it offline until ${day(reader.offline_until, timeZone)}${reader.wanted ? ", asked back" : ""}`;
}

export const hasIt = (file: Pick<ClubFile, "readers">, me: string): FileReader | null => file.readers.find((r) => r.user_id === me) ?? null;

/** A book in one format, as a club has it: a copy from each member who shares it. */
export interface SharedCopies {
  format: FileFormat;
  /** Newest first, but the copy you have before the others. */
  files: ClubFile[];
  /** Yours, when you are one of them. */
  mine: ClubFile | null;
  free: number;
}

/** A book's files put together by format, the one you have first. */
export function sharedCopies(files: readonly ClubFile[], me: string): SharedCopies[] {
  const sorted = [...files].sort((a, b) => Number(!!hasIt(b, me)) - Number(!!hasIt(a, me)));
  return [...new Set(sorted.map((f) => f.format))].map((format) => {
    const all = sorted.filter((f) => f.format === format);
    return { format, files: all, mine: all.find((f) => f.owner_id === me) ?? null, free: all.filter((f) => f.free).length };
  });
}

/** How a book stands: "Free to open", "1 of 2 copies free", "Sage has this open". */
export function copiesText({ files, free }: Pick<SharedCopies, "files" | "free">, me: string, timeZone: string): string {
  const mine = files.map((f) => hasIt(f, me)).find(Boolean);
  if (mine) return readerText(mine, me, timeZone);
  if (files.length > 1) return free ? `${free} of ${files.length} copies free` : `All ${files.length} copies are in use`;
  const [reader] = files[0].readers;
  return reader ? readerText(reader, me, timeZone) : "Free to open";
}

/** Whose copies they are: "Yours", "From Ana", "From you and Ana", "From Ana, Leo and 2 more". */
export function ownersText({ files, mine }: Pick<SharedCopies, "files" | "mine">, name: (id: string) => string): string {
  if (mine && files.length === 1) return "Yours";
  return `From ${listedShort([...(mine ? ["you"] : []), ...files.filter((f) => f !== mine).map((f) => name(f.owner_id))])}`;
}

/** The others who have one, when the line above can't speak for them, with the copy each has. */
export const otherReaders = ({ files, mine }: Pick<SharedCopies, "files" | "mine">, me: string): { file: ClubFile; reader: FileReader }[] =>
  mine || files.length > 1 ? files.flatMap((file) => file.readers.filter((r) => r.user_id !== me).map((reader) => ({ file, reader }))) : [];

/**
 * Whose yes to ask for: one owner's, for the copy that goes offline. The copy you have
 * offline, then whoever you asked already, the one you have open, and one that is free. Somebody who
 * said no comes last.
 */
export function copyToAskFor(files: readonly ClubFile[], me: string): ClubFile {
  const rank = (f: ClubFile) => {
    if (hasIt(f, me)?.offline_until) return 0;
    if (f.my_request) return f.my_request.status === "declined" ? 5 : 1;
    return hasIt(f, me) ? 2 : f.free ? 3 : 4;
  };
  return [...files].sort((a, b) => rank(a) - rank(b))[0];
}

/** Said before you ask, with whose copy it would be. */
export const offlineNote = (owner: string): string => `To read with no connection, ask ${owner} for some days. It's saved in the app until they're over.`;

/** A clubmate has a copy of one of these that is free. Not when you share it yourself: you have it. */
export const canBorrow = (files: readonly ClubFile[], me: string): boolean => sharedCopies(files, me).some((s) => !s.mine && s.free > 0);

/** On the shelf's edge: the copy you have, a question waiting for you, else whether you can open one. */
export function lendingLabel(files: readonly ClubFile[], me: string, timeZone: string): string {
  const offline = files.map((f) => hasIt(f, me)?.offline_until).find(Boolean);
  if (offline) return `Yours until ${day(offline, timeZone)}`;
  const waiting = files.reduce((n, f) => n + (f.requests?.length ?? 0), 0);
  if (waiting) return waiting === 1 ? "1 request" : `${waiting} requests`;
  if (canBorrow(files, me)) return "Borrow";
  if (files.some((f) => f.owner_id === me)) return "You share this";
  const back = files.map((f) => (f.readers.every((r) => r.offline_until) ? f.readers.map((r) => r.offline_until!).sort()[0] : null));
  const first = back.every(Boolean) ? back.sort()[0] : null;
  return first ? `Offline until ${day(first, timeZone)}` : "In use";
}

/** "Leo asks to borrow this for 3 days." */
export const requestText = (name: string, days: number): string => `${name} asks to borrow this for ${daysText(days)}, offline.`;

/** What a yes costs its owner, said before they answer. */
export const yesMeans = (copies: number, name: string): string =>
  copies === 1
    ? `If you say yes, you can't open it yourself while ${name} has it.`
    : `If you say yes, your copy is out while ${name} has it. You can open it only when somebody else's is free.`;

/** Where your own question stands. */
export function myRequestText({ days, status }: NonNullable<ClubFile["my_request"]>, owner: string): string {
  if (status === "asked") return `You asked ${owner} for ${daysText(days)}. Waiting for an answer.`;
  if (status === "allowed") return `${owner} said yes to ${daysText(days)}. They start when you save it in the iPhone app, within a week.`;
  return `${owner} said not this time. You can ask again tomorrow.`;
}

/** The files of one book. */
export const filesOf = (files: readonly ClubFile[], bookId: string): ClubFile[] => files.filter((f) => f.book.id === bookId);

/** The books to borrow, each once, in the order they came (newest first). */
export function booksToBorrow(files: readonly ClubFile[]): ClubFile["book"][] {
  const books = new Map<string, ClubFile["book"]>();
  for (const { book } of files) if (!books.has(book.id)) books.set(book.id, book);
  return [...books.values()];
}

/** Under a book in "Books you share": "Ebook · Early Birds, Night Owls". */
export const sharedText = ({ format, clubs }: Pick<SharedBook, "format" | "clubs">): string => `${formatName(format)} · ${clubs.join(", ")}`;

/** Why nobody can open one of them right now. */
export const pausedText = (paused: SharedBook["paused"]): string | null =>
  paused && { private: "Nobody can open it while you keep it private.", off: "Borrowing is off right now, so nobody can open it." }[paused];

const REFUSALS: readonly [string, string][] = [
  ["lending_is_off", "Borrowing books is off for this club right now."],
  ["not_in_library", "Add this book to your library first, then share it."],
  ["book_is_private", "You keep this book private, so it can't be shared. You can change that on its page."],
  ["not_shared", "This book isn't shared with the club any more."],
  ["said_no", "The answer was not this time. You can ask again tomorrow."],
];

/** The database's refusals, in words. */
export const explained = (message: string): string | null => REFUSALS.find(([code]) => message.includes(code))?.[1] ?? null;
