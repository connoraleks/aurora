/**
 * The books members have in common, in words. Apart from club-room.ts, because the card opens in
 * the browser and needs only this. Mirrored on iPhone in ios/Aurora/Domain/ClubRoom.swift.
 */

import type { SpaceBook } from "./profile-space";
import { formatCount, listed } from "./words";

export interface SharedBook extends SpaceBook {
  /** The members who finished it, by id. */
  readers: string[];
}

/** Books in common shown before "All 21": one row. */
export const SHARED_SHOWN = 4;

/** The card before there is anything in it. */
export function sharedEmpty(members: number): string {
  return members < 2 ? "Once someone joins, the books you've both finished show up here." : "Nothing yet. Finish a book someone here has read and it shows up here.";
}

/** Who read it, for a screen reader: "Ana, Sam and Leo". */
export const sharedReaders = (names: readonly string[]): string => (names.length ? listed(names) : "members");

const COUNT_WORDS = ["", "", "both", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];

/** "All four of you have read", before the title of the book the most members have finished. Null when it's only a pair of them. */
export function sharedLine(shared: readonly SharedBook[], members: number): { text: string; book: SharedBook } | null {
  const top = shared[0];
  if (!top) return null;
  const n = top.readers.length;
  const word = COUNT_WORDS[n] ?? formatCount(n);
  if (n >= members) return { text: n === 2 ? "Both of you have read" : `All ${word} of you have read`, book: top };
  if (n < 3) return null;
  return { text: `${word.charAt(0).toUpperCase()}${word.slice(1)} of you have read`, book: top };
}
