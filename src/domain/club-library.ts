/**
 * The club library: the books a club is reading, which each member opens from their own copy, free
 * books anyone in it can read or listen to, and the ones members lend each other
 * (book-lending.ts). This file holds what both apps say about a book there; ios/Aurora/Domain/ClubLibrary.swift says the same, and the tests on both sides use the
 * same cases. Pure TypeScript.
 *
 * "Free for everyone" means a Standard Ebooks or LibriVox edition: both only take books that are
 * out of copyright in the US (see 20270403000200_club_library.sql). The club never learns which
 * books or files a member has. A book's label about your copy is worked out for you alone.
 */

import { sameTitle } from "./get-a-copy";
import { percentText } from "./progress";
import type { ShelfLabel } from "./shelf-label";
import { firstName } from "./words";

/** Someone's copy of a book in the library, as far as you may see it. */
export interface LibraryCopy {
  user_id: string;
  book_id: string;
  status: string;
  progress_percent: number;
  /** 1 to 10, in half stars. */
  rating: number | null;
}

/** What a free book can be had as. */
export interface Editions {
  ebook: boolean;
  audiobook: boolean;
}

export const editionsOf = (book: { standard_ebooks_id: string | null; librivox_id: string | null }): Editions => ({
  ebook: !!book.standard_ebooks_id,
  audiobook: !!book.librivox_id,
});

/** "Ebook and audiobook", under a book in "Add a free book". */
export function editionsText({ ebook, audiobook }: Editions): string {
  if (ebook && audiobook) return "Ebook and audiobook";
  return audiobook ? "Audiobook" : "Ebook";
}

/** "Read or listen", on the shelf's edge. */
export function openText({ ebook, audiobook }: Editions): string {
  if (ebook && audiobook) return "Read or listen";
  return audiobook ? "Listen" : "Read";
}

/** Your place in a book comes first on its label, wherever it stands: your bar, then your stars. */
function yours(copy: LibraryCopy | null): ShelfLabel["second"] | null {
  if (copy?.status === "reading") return { kind: "progress", percent: copy.progress_percent };
  if (copy?.status === "finished") return copy.rating != null ? { kind: "stars", rating: copy.rating } : { kind: "text", text: "You finished it" };
  if (copy?.status === "did_not_finish") return { kind: "text", text: "You put it down" };
  return null;
}

const label = (title: string, second: ShelfLabel["second"]): ShelfLabel => ({ number: null, title, second, end: null });

/**
 * A book the club is reading. `files` is what you have on this device (the iPhone app knows; the
 * website never does, and passes nothing). `canBorrow` is whether a clubmate has a copy to lend.
 */
export function clubReadLabel(title: string, mine: LibraryCopy | null, files: Editions = { ebook: false, audiobook: false }, canBorrow = false): ShelfLabel {
  const has = files.ebook || files.audiobook;
  return label(title, yours(mine) ?? { kind: "text", text: has ? openText(files) : canBorrow ? "Borrow" : "Get a copy" });
}

/** A free book: your place, else who in the club is reading it (by name), else how it opens. */
export function freeBookLabel(title: string, mine: LibraryCopy | null, readers: readonly string[], editions: Editions): ShelfLabel {
  const others =
    readers.length === 0 ? openText(editions) : readers.length === 1 ? `${firstName(readers[0])} is reading` : `${readers.length} reading it`;
  return label(title, yours(mine) ?? { kind: "text", text: others });
}

/** Everyone with a place in this book, furthest first: "In the club" on its panel. */
export function placesIn(bookId: string, copies: readonly LibraryCopy[]): LibraryCopy[] {
  const rank = (c: LibraryCopy) => (c.status === "finished" ? 101 : c.progress_percent);
  return copies.filter((c) => c.book_id === bookId && (c.status === "reading" || c.status === "finished")).sort((a, b) => rank(b) - rank(a));
}

/** "71%", or "Finished". */
export const placeText = (copy: LibraryCopy): string => (copy.status === "finished" ? "Finished" : percentText(copy.progress_percent));

/** "You're at 42%", beside the author on the panel; null when you haven't started. */
export function yourPlaceText(copy: LibraryCopy | null): string | null {
  if (copy?.status === "reading") return `You're at ${percentText(copy.progress_percent)}`;
  if (copy?.status === "finished") return "You finished it";
  return null;
}

/** A free book as "Add a free book" lists it. The iPhone app reads the same from /api/v1/books/free. */
export interface FreeBook extends Editions {
  /** The catalog's id, when the book is in it already. */
  bookId: string | null;
  title: string;
  authors: string[];
  coverUrl: string | null;
  publishedYear: number | null;
  inLibrary: boolean;
  /** What to send back to add it, when it isn't in the catalog. */
  candidate: unknown;
}

/** Well-known books that Standard Ebooks and LibriVox both have: "Try one of these". */
export const FREE_CLASSICS: readonly { title: string; author: string }[] = [
  { title: "The Secret Garden", author: "Frances Hodgson Burnett" },
  { title: "The Adventures of Sherlock Holmes", author: "Arthur Conan Doyle" },
  { title: "Alice's Adventures in Wonderland", author: "Lewis Carroll" },
  { title: "Frankenstein", author: "Mary Shelley" },
  { title: "Pride and Prejudice", author: "Jane Austen" },
  { title: "Dracula", author: "Bram Stoker" },
  { title: "The Time Machine", author: "H. G. Wells" },
  { title: "Jane Eyre", author: "Charlotte Brontë" },
  { title: "The Picture of Dorian Gray", author: "Oscar Wilde" },
  { title: "Treasure Island", author: "Robert Louis Stevenson" },
  { title: "The Moonstone", author: "Wilkie Collins" },
  { title: "Little Women", author: "Louisa May Alcott" },
  { title: "The Great Gatsby", author: "F. Scott Fitzgerald" },
  { title: "A Room with a View", author: "E. M. Forster" },
  { title: "The Wonderful Wizard of Oz", author: "L. Frank Baum" },
  { title: "Wuthering Heights", author: "Emily Brontë" },
  { title: "The Count of Monte Cristo", author: "Alexandre Dumas" },
  { title: "The War of the Worlds", author: "H. G. Wells" },
  { title: "Around the World in Eighty Days", author: "Jules Verne" },
  { title: "Emma", author: "Jane Austen" },
  { title: "Great Expectations", author: "Charles Dickens" },
  { title: "The Call of the Wild", author: "Jack London" },
  { title: "The Age of Innocence", author: "Edith Wharton" },
  { title: "Strange Case of Dr Jekyll and Mr Hyde", author: "Robert Louis Stevenson" },
];

/** The first classics a club doesn't have in its library yet. */
export function classicsToTry(inLibrary: readonly string[], count = 6): { title: string; author: string }[] {
  return FREE_CLASSICS.filter((c) => !inLibrary.some((title) => sameTitle(title, c.title))).slice(0, count);
}

/** What stopped a book from going in the library, in words for the reader. */
export const LIBRARY_ADD_ERRORS = {
  not_free: "We couldn't find a free edition of that book, so it can't go in the club library.",
  unreachable: "The free libraries aren't answering right now. Try again in a minute.",
  full: "The club library is full. Remove a book to add another.",
  failed: "That didn't work. Try again in a moment.",
} as const;
export type LibraryAddError = keyof typeof LIBRARY_ADD_ERRORS;

/** Said under a free book: what "free" rests on. */
export const FREE_NOTE = "Out of copyright in the US. If you live somewhere else, check your country's rules.";
/** Said under the library. */
export const LIBRARY_NOTE = "Your own copies open from your own storage. The club never sees which books you have.";
/** Said under "Add a free book". */
export const ADD_NOTE = "Any member can add one. Only books that are out of copyright in the US show up here, because everyone in the club can open them.";
