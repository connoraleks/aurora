/**
 * Lending book files in a club, from a member's own computer. The database counts the copies and
 * says who may open what (supabase/migrations/20270404000300_book_file_lending.sql); this is what
 * the website says about it. The iPhone app says the same (ios/Aurora/Domain/BookLending.swift),
 * and the tests on both sides use the same cases. Books are opened on the iPhone, so what decides
 * whether one may be opened is there. Pure TypeScript.
 *
 * Paper books friends lend each other are another thing: src/domain/lending.ts.
 */

import type { Borrower, ClubFile, FileFormat } from "./book-lending-answers";
import { dayKey, shortDay } from "./days";

export const MAX_COPIES = 10;

export const BOOK_LENDING_COPY = {
  note: "Each copy goes to one person at a time, for up to three weeks. The file comes straight from its owner's computer. Book Worms never has it.",
  /** On the website, which can't open one. */
  openIt: "Books you borrow open in the iPhone app.",
  /** Where the library's own note stands, when the club lends. */
  libraryNote: "Your own copies open from your own storage. The club only sees the books you share here.",
  empty: "Share a book you own from your computer. The club can borrow as many copies as you have.",
  stopDetail: "Anyone who has it loses it the next time they're online.",
} as const;

const day = (instant: string, timeZone: string) => shortDay(dayKey(instant, timeZone));

export const formatName = (format: FileFormat): string => ({ ebook: "Ebook", comic: "Comic", audiobook: "Audiobook" })[format];

/** "1 of 2 copies free", "Out until Jan 17". */
export function copiesText({ copies, free, back_by }: Pick<ClubFile, "copies" | "free" | "back_by">, timeZone: string): string {
  if (free > 0) return copies === 1 ? "1 copy, free now" : `${free} of ${copies} copies free`;
  if (back_by) return `${copies === 1 ? "Out" : `All ${copies} out`} until ${day(back_by, timeZone)}`;
  // None is with a clubmate, so its owner is reading the last one. Said without saying so: they may
  // keep what they read to themselves.
  return "With its owner";
}

/** The end of "Yours · …" on your own. */
export const myCopiesText = (file: Pick<ClubFile, "copies" | "free" | "back_by">, timeZone: string): string =>
  file.free === 0 && !file.back_by ? "with you while you read it" : copiesText(file, timeZone);

/** A clubmate has a copy of one of these that is free. */
export const canBorrow = (files: readonly ClubFile[], me: string): boolean => files.some((f) => f.free > 0 && f.owner_id !== me && !f.my_loan);

/** On the shelf's edge: your loan, else whether you can have one. */
export function lendingLabel(files: readonly ClubFile[], me: string, timeZone: string): string {
  const loan = files.find((f) => f.my_loan?.open)?.my_loan;
  if (loan) return `Yours until ${day(loan.due_at, timeZone)}`;
  if (canBorrow(files, me)) return "Borrow";
  const mine = files.find((f) => f.owner_id === me);
  if (mine) return mine.loans?.length ? `Yours, ${mine.loans.length} out` : "You share this";
  const back = files.flatMap((f) => f.back_by ?? []).sort()[0];
  return back ? `Out until ${day(back, timeZone)}` : "With its owner";
}

/** "Until Jan 17", "Asked back, by Jan 17". */
export const borrowerText = (b: Pick<Borrower, "due_at" | "recalled">, timeZone: string): string =>
  `${b.recalled ? "Asked back, by" : "Until"} ${day(b.due_at, timeZone)}`;

/** The end of "From Ana · …" on a clubmate's copy. */
export function theirCopyText(file: ClubFile, timeZone: string): string {
  if (!file.my_loan) return copiesText(file, timeZone);
  return file.my_loan.open ? `yours until ${day(file.my_loan.due_at, timeZone)}` : "on its way back";
}

/** A book's files in the order its panel lists them: the one you have first. */
export const filesOf = (files: readonly ClubFile[], bookId: string): ClubFile[] =>
  files.filter((f) => f.book.id === bookId).sort((a, b) => Number(!!b.my_loan?.open) - Number(!!a.my_loan?.open));

/** The books to borrow, each once, in the order they came (newest first). */
export function booksToBorrow(files: readonly ClubFile[]): ClubFile["book"][] {
  const books = new Map<string, ClubFile["book"]>();
  for (const { book } of files) if (!books.has(book.id)) books.set(book.id, book);
  return [...books.values()];
}

const REFUSALS: readonly [string, string][] = [
  ["lending_is_off", "Borrowing books is off for this club right now."],
  ["not_your_server", "That computer isn't connected any more. Add it again under Where your books live."],
  ["not_in_library", "Add this book to your library first, then share it."],
  ["book_is_private", "You keep this book private, so it can't be shared. You can change that on its page."],
  ["not_shared", "This book isn't shared with the club any more."],
  ["your_own", "This is your own copy."],
  ["going_back", "You're still giving this one back. Open Book Worms on the other iPhone or iPad you read it on, then try again."],
  ["too_many_loans", "You have five borrowed books, which is the most at once. Return one first."],
  ["all_out", "Someone just took the last copy. Try again when one is back."],
  ["too_many_servers", "You have five computers connected, which is the most. Disconnect one first."],
];

/** The database's refusals, in words. */
export const explained = (message: string): string | null => REFUSALS.find(([code]) => message.includes(code))?.[1] ?? null;
