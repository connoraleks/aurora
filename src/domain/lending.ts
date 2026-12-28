/**
 * The lending shelf: paper books and comics friends lend each other. One copy, one reader at a
 * time, and it is always its owner's. The database decides who sees what and who gets it next
 * (my_lending(), my_borrowing(), friends_lending()); this holds the shapes, the grouping and the
 * wording. Mirrored on iPhone in ios/Aurora/Domain/Lending.swift.
 */

import { addDays, formatDay } from "./days";
import type { NoteBook, NotePerson } from "./friend-notes";
import { percentText } from "./progress";
import type { ShelfLabel } from "./shelf-label";
import { firstName as first } from "./words";

export const LEND_NOTE_MAX = 140;
export const LOAN_MESSAGE_MAX = 200;
/** When whoever has it is reminded: two weeks, four, or no date. */
export const REMIND_CHOICES: readonly { days: number | null; label: string }[] = [
  { days: 14, label: "2 weeks" },
  { days: 28, label: "4 weeks" },
  { days: null, label: "No date" },
];
/** What a copy starts with when you lend it from its menu. */
export const REMIND_FIRST = 28;
/** Two more weeks can be asked for in the last week. */
export const MORE_TIME_DAYS = 7;
/** How close the day is before it waits in Social's For you. */
const DUE_SOON_DAYS = 3;

/** The words that stay the same wherever they show. */
export const LENDING_COPY = {
  promise: "It is always your book. You say yes to each person, you can ask for it back at any time, and it comes to you before anyone waiting.",
  privateBook: "This book is private, so friends can't see it or borrow it. Turn off Private to lend it.",
  hiddenLibrary: "Your library is set to Only me, so friends won't see this until you share it in Settings.",
  paperOnly: "For the paper book or comic on your shelf, not a file.",
  free: "Out of copyright in the US, so there's no waiting and nothing to give back. Your friend gets a link to the free edition.",
  emptyTitle: "Nothing to borrow yet",
  saidNotNow: "Not now. They can ask again in two weeks.",
  lentNow: "Friends can now borrow your paper copy",
  lentHidden: "On your lending shelf. Friends will see it once you share your library.",
  empty: "When a friend marks a paper book or comic they'd lend, it stands here. To lend one of yours, hold it in your Library, or right-click it, and choose Lend this copy.",
} as const;

export interface LoanRequest {
  id: string;
  person: NotePerson | null;
  asked_at: string;
  message: string | null;
}

/** One of your copies: on the lending shelf, out with a friend, or both. */
export interface MyCopy {
  user_book_id: string;
  book: NoteBook;
  on: boolean;
  remind_days: number | null;
  note: string | null;
  /** You asked for it back: it's yours until you lend it again. */
  kept: boolean;
  loan: { id: string; person: NotePerson | null; lent_at: string; due_on: string | null; asked_back: boolean; percent: number | null } | null;
  waiting: LoanRequest[];
}

/** A friend's copy you have, or have asked for. */
export interface Borrowing {
  id: string;
  status: "asked" | "lent";
  user_book_id: string;
  owner: NotePerson | null;
  book: NoteBook;
  /** Your own entry for it, in whichever edition you track. */
  my_book_id: string | null;
  asked_at: string;
  due_on: string | null;
  asked_back: boolean;
  ask_back_note: string | null;
  note: string | null;
  place: number | null;
  out: boolean;
}

/** A copy a friend would lend you. */
export interface FriendCopy {
  user_book_id: string;
  owner: NotePerson;
  book: NoteBook;
  comic: boolean;
  state: "home" | "out" | "kept";
  remind_days: number | null;
  due_on: string | null;
  with_me: boolean;
  /** Who has it, when you may see that reader. */
  holder: NotePerson | null;
  percent: number | null;
  waiting: { person: NotePerson | null; me: boolean; asked_at: string }[];
  my_request: string | null;
  not_now: boolean;
}

export interface FreeBook extends NoteBook {
  ebook: boolean;
  audiobook: boolean;
  mine: boolean;
}

// --- Reading what the database hands over -----------------------------------

type Raw = Record<string, unknown>;
const object = (raw: unknown): Raw | null => (raw && typeof raw === "object" ? (raw as Raw) : null);
const list = (raw: unknown): Raw[] => (Array.isArray(raw) ? raw : []).map(object).filter((r): r is Raw => !!r);
const text = (raw: unknown): string | null => (typeof raw === "string" && raw ? raw : null);
const number = (raw: unknown): number | null => (raw == null || Number.isNaN(Number(raw)) ? null : Number(raw));
const day = (raw: unknown): string | null => (typeof raw === "string" && /^\d{4}-\d{2}-\d{2}/.test(raw) ? raw.slice(0, 10) : null);

function person(raw: unknown): NotePerson | null {
  const p = object(raw);
  if (!p || typeof p.id !== "string" || typeof p.username !== "string") return null;
  return { id: p.id, username: p.username, display_name: text(p.display_name) ?? p.username, avatar_url: text(p.avatar_url) };
}

function book(raw: unknown): NoteBook | null {
  const b = object(raw);
  if (!b || typeof b.id !== "string" || typeof b.title !== "string") return null;
  return {
    id: b.id,
    title: b.title,
    authors: Array.isArray(b.authors) ? b.authors.filter((a): a is string => typeof a === "string") : [],
    cover_url: text(b.cover_url),
  };
}

export function parseMyLending(raw: unknown): MyCopy[] {
  return list(raw).flatMap((r) => {
    const b = book(r.book);
    const id = text(r.user_book_id);
    if (!b || !id) return [];
    const loan = object(r.loan);
    return [
      {
        user_book_id: id,
        book: b,
        on: r.on === true,
        remind_days: number(r.remind_days),
        note: text(r.note),
        kept: r.kept === true,
        loan:
          loan && typeof loan.id === "string"
            ? {
                id: loan.id,
                person: person(loan.person),
                lent_at: String(loan.lent_at ?? ""),
                due_on: day(loan.due_on),
                asked_back: loan.asked_back === true,
                percent: number(loan.percent),
              }
            : null,
        waiting: list(r.waiting).flatMap((w) =>
          typeof w.id === "string" ? [{ id: w.id, person: person(w.person), asked_at: String(w.asked_at ?? ""), message: text(w.message) }] : [],
        ),
      },
    ];
  });
}

export function parseBorrowing(raw: unknown): Borrowing[] {
  return list(raw).flatMap((r) => {
    const b = book(r.book);
    const id = text(r.id);
    const copy = text(r.user_book_id);
    if (!b || !id || !copy || (r.status !== "asked" && r.status !== "lent")) return [];
    return [
      {
        id,
        status: r.status,
        user_book_id: copy,
        owner: person(r.owner),
        book: b,
        my_book_id: text(r.my_book_id),
        asked_at: String(r.asked_at ?? ""),
        due_on: day(r.due_on),
        asked_back: r.asked_back === true,
        ask_back_note: text(r.ask_back_note),
        note: text(r.note),
        place: number(r.place),
        out: r.out === true,
      },
    ];
  });
}

export function parseFriendsLending(raw: unknown): FriendCopy[] {
  return list(raw).flatMap((r) => {
    const b = book(r.book);
    const owner = person(r.owner);
    const id = text(r.user_book_id);
    if (!b || !owner || !id) return [];
    return [
      {
        user_book_id: id,
        owner,
        book: b,
        comic: object(r.book)?.comic === true,
        state: r.state === "out" || r.state === "kept" ? r.state : "home",
        remind_days: number(r.remind_days),
        due_on: day(r.due_on),
        with_me: r.with_me === true,
        holder: person(r.holder),
        percent: number(r.percent),
        waiting: list(r.waiting).map((w) => ({ person: person(w.person), me: w.me === true, asked_at: String(w.asked_at ?? "") })),
        my_request: text(r.my_request),
        not_now: r.not_now === true,
      },
    ];
  });
}

export function parseFreeBooks(raw: unknown): FreeBook[] {
  return list(raw).flatMap((r) => {
    const b = book(r);
    return b ? [{ ...b, ebook: r.ebook === true, audiobook: r.audiobook === true, mine: r.mine === true }] : [];
  });
}

// --- Words ------------------------------------------------------------------

export const firstName = (p: Pick<NotePerson, "display_name"> | null, unknown = "A friend"): string => (p && first(p.display_name)) || unknown;

/** "Jan 9", with the year when it isn't this one. Both are YYYY-MM-DD. */
export function loanDay(date: string, today: string): string {
  return formatDay(date, {
    month: "short",
    day: "numeric",
    ...(date.slice(0, 4) === today.slice(0, 4) || date < addDays(today, 180) ? {} : { year: "numeric" }),
  });
}

/** "1st", "2nd", "3rd", "11th". */
export function ordinal(n: number): string {
  const tens = n % 100;
  const end = tens >= 11 && tens <= 13 ? "th" : (["th", "st", "nd", "rd"][n % 10] ?? "th");
  return `${n}${end}`;
}

/** The short answer on a book's "Lend this copy" row in More. */
export function lendRowValue(copy: MyCopy | null): string {
  if (copy?.loan) return `With ${firstName(copy.loan.person)}`;
  if (!copy?.on) return "Off";
  if (copy.kept) return "Yours for now";
  if (copy.waiting.length > 0) return copy.waiting.length === 1 ? `${firstName(copy.waiting[0].person)} asked` : `${copy.waiting.length} waiting`;
  return "Friends can borrow it";
}

/** "Lend this copy" in the menu behind a book: lend it at once, or see how it's lent. */
export interface LendMenu {
  /** On the lending shelf, or out with a friend. */
  on: boolean;
  /** The short answer under it. */
  value: string;
}

/**
 * What the menu behind a book of yours offers. Null when there's no paper copy of yours to lend: a
 * friend's copy, one you only want to read, an ebook or an audiobook. A copy that's already on the
 * lending shelf keeps its row, whatever it is. A book's own Lend row is there for the rest.
 */
export function lendMenu(entry: { id: string; bookId: string; status: string; format: string | null }, lending: MyCopy[], borrowing: Borrowing[]): LendMenu | null {
  const copy = lending.find((c) => c.user_book_id === entry.id) ?? null;
  const paper = entry.status !== "want_to_read" && (entry.format ?? "physical") === "physical";
  if (!copy && (!paper || borrowing.some((b) => b.status === "lent" && b.my_book_id === entry.bookId))) return null;
  return { on: !!copy && (copy.on || !!copy.loan), value: lendRowValue(copy) };
}

/** "Priya is 34% in", or "Priya has it" when that's all you may know. */
export function holderLine(who: NotePerson | null, percent: number | null): string {
  if (percent == null || percent <= 0) return `${firstName(who)} has it`;
  return percent >= 100 ? `${firstName(who)} finished it` : `${firstName(who)} is ${percentText(percent)} in`;
}

/** "Due back Jan 9", "Was due Jan 9", "No return date". */
export function dueLine(due: string | null, today: string): string {
  if (!due) return "No return date";
  return due < today ? `Was due ${loanDay(due, today)}` : `Due back ${loanDay(due, today)}`;
}

/** How a borrowed book's card opens: whose it is and when it goes back. */
export function borrowedLine(loan: Borrowing, today: string): { title: string; detail: string | null } {
  const owner = firstName(loan.owner);
  if (loan.asked_back) return { title: `${owner} asked for it back`, detail: loan.ask_back_note ? `“${loan.ask_back_note}”` : "Give it back when you next see each other." };
  const due = loan.due_on ? (loan.due_on < today ? `Was due ${loanDay(loan.due_on, today)}` : `Goes back by ${loanDay(loan.due_on, today)}`) : null;
  return { title: `Borrowed from ${owner}`, detail: [due, loan.note && `“${loan.note}”`].filter(Boolean).join(" · ") || null };
}

export function canHaveMoreTime(loan: Borrowing, today: string): boolean {
  return loan.status === "lent" && !loan.asked_back && loan.due_on != null && loan.due_on <= addDays(today, MORE_TIME_DAYS);
}

const waitingText = (n: number) => `${n} waiting`;

/** A friend's copy as one offer: "Borrow Priya's copy", how things stand, and what the button does. */
export function borrowOffer(copy: FriendCopy, today: string): { title: string; detail: string; action: string } {
  const owner = firstName(copy.owner);
  const place = copy.waiting.findIndex((w) => w.me) + 1;
  const waiting = copy.waiting.length;
  if (copy.with_me) return { title: `You have ${owner}'s copy`, detail: dueLine(copy.due_on, today), action: "Open" };
  if (copy.my_request && place > 0)
    return {
      title: `You asked for ${owner}'s copy`,
      detail: place === 1 && copy.state === "home" ? `Waiting for ${owner} to say yes` : `You're ${ordinal(place)} on the waitlist`,
      action: "Open",
    };
  const line = waiting > 0 ? waitingText(waiting) : null;
  const where =
    copy.state === "home"
      ? "At home now"
      : copy.state === "kept"
        ? `${owner} is keeping it for now`
        : [holderLine(copy.holder, copy.percent), copy.due_on && copy.due_on >= today && `due back ${loanDay(copy.due_on, today)}`].filter(Boolean).join(", ");
  return {
    title: `Borrow ${owner}'s copy`,
    detail: [where, line].filter(Boolean).join(" · "),
    action: copy.not_now ? "See" : copy.state === "home" && waiting === 0 ? "Ask" : "Join waitlist",
  };
}

/** The friends' lending shelf: what you can ask for now, then what's out (or kept) with its waitlist. */
export function friendShelves(copies: FriendCopy[]): { key: "home" | "out"; title: string; copies: FriendCopy[] }[] {
  const home = copies.filter((c) => c.state === "home");
  const out = copies.filter((c) => c.state !== "home");
  return [
    { key: "home" as const, title: "Ask to borrow", copies: home },
    // With you first, then the ones you wait for.
    { key: "out" as const, title: "Lent out", copies: [...out].sort((a, b) => Number(b.with_me) - Number(a.with_me) || Number(!!b.my_request) - Number(!!a.my_request)) },
  ].filter((s) => s.copies.length > 0);
}

/** The friends to choose from over the shelf, by name, with how many each would lend. */
export function lendingFriends(copies: FriendCopy[]): { person: NotePerson; count: number }[] {
  const by = new Map<string, { person: NotePerson; count: number }>();
  for (const c of copies) by.set(c.owner.id, { person: c.owner, count: (by.get(c.owner.id)?.count ?? 0) + 1 });
  return [...by.values()].sort((a, b) => a.person.display_name.localeCompare(b.person.display_name));
}

/** The label under a friend's copy: whose it is, or who has it. */
export function friendCopyLabel(copy: FriendCopy, today: string): ShelfLabel {
  const place = copy.waiting.findIndex((w) => w.me) + 1;
  const second =
    copy.with_me ? "With you"
    : place > 0 ? (place === 1 && copy.state === "home" ? "You asked" : `You're ${ordinal(place)}`)
    : copy.state === "home" ? firstName(copy.owner)
    : copy.state === "kept" ? `With ${firstName(copy.owner)}`
    : copy.holder ? `With ${firstName(copy.holder)}`
    : copy.due_on && copy.due_on >= today ? `Back ${loanDay(copy.due_on, today)}`
    : "Lent out";
  const who = copy.with_me ? null : copy.state === "out" ? copy.holder : copy.owner;
  return { number: null, title: copy.book.title, second: { kind: "text", text: second }, end: null, who: place > 0 ? copy.owner : who };
}

/** Your own copy in the Library's Lending shelf: who has it and how far, or that it's home. */
export function myCopyLabel(copy: MyCopy, today: string): ShelfLabel {
  const base = { number: null, title: copy.book.title, end: null };
  if (copy.loan) {
    const { percent, due_on, person: who } = copy.loan;
    return {
      ...base,
      who,
      second: percent != null && percent > 0 ? { kind: "progress", percent } : { kind: "text", text: due_on && due_on >= today ? `Back ${loanDay(due_on, today)}` : `With ${firstName(who)}` },
    };
  }
  return { ...base, who: null, second: { kind: "text", text: copy.kept ? "Yours for now" : copy.waiting.length > 0 ? waitingText(copy.waiting.length) : "At home" } };
}

/** A borrowed book in the Library: whose it is and when it goes back. */
export function borrowedLabel(loan: Borrowing, today: string): ShelfLabel {
  const text = loan.asked_back ? "Asked back" : loan.due_on ? (loan.due_on < today ? `Was due ${loanDay(loan.due_on, today)}` : `By ${loanDay(loan.due_on, today)}`) : firstName(loan.owner);
  return { number: null, title: loan.book.title, second: { kind: "text", text }, end: null, who: loan.owner };
}

/** The Library's own Lending and Borrowed shelves: their groups, by the id of each entry in your library. */
export interface LoanShelf {
  id: "lending" | "borrowed";
  name: string;
  groups: { key: string; title: string; entryIds: string[] }[];
  labels: Record<string, ShelfLabel>;
}

/** Empty ones are left out, so a Library that lends nothing looks as it did. */
export function loanShelves(lending: MyCopy[], borrowing: Borrowing[], entries: readonly { id: string; book: { id: string } }[], today: string): LoanShelf[] {
  const mine = new Set(entries.map((e) => e.id));
  const byBook = new Map(entries.map((e) => [e.book.id, e.id]));
  const copies = lending.filter((c) => mine.has(c.user_book_id));
  const held = borrowing.flatMap((loan) => {
    const id = loan.status === "lent" && loan.my_book_id ? byBook.get(loan.my_book_id) : undefined;
    return id ? [{ id, loan }] : [];
  });
  const shelves: LoanShelf[] = [
    {
      id: "lending",
      name: "Lending",
      groups: [
        { key: "loan-out", title: "With friends", entryIds: copies.filter((c) => c.loan).map((c) => c.user_book_id) },
        { key: "loan-home", title: "At home", entryIds: copies.filter((c) => !c.loan).map((c) => c.user_book_id) },
      ].filter((g) => g.entryIds.length > 0),
      labels: Object.fromEntries(copies.map((c) => [c.user_book_id, myCopyLabel(c, today)])),
    },
    {
      id: "borrowed",
      name: "Borrowed",
      groups: held.length > 0 ? [{ key: "loan-with-me", title: "From friends", entryIds: held.map((h) => h.id) }] : [],
      labels: Object.fromEntries(held.map((h) => [h.id, borrowedLabel(h.loan, today)])),
    },
  ];
  return shelves.filter((s) => s.groups.length > 0);
}

/** What waits in Social's "For you": a request to answer, or a book that should go back soon. */
export type LoanInboxItem =
  | { kind: "request"; copy: MyCopy; request: LoanRequest; more: number }
  | { kind: "return"; loan: Borrowing };

export function loanInbox(lending: MyCopy[], borrowing: Borrowing[], today: string): LoanInboxItem[] {
  return [
    // One row a copy: whoever asked first. Nothing to answer while it's out, or while you keep it.
    ...lending
      .filter((c) => c.on && !c.loan && !c.kept && c.waiting.length > 0)
      .map((copy) => ({ kind: "request" as const, copy, request: copy.waiting[0], more: copy.waiting.length - 1 })),
    ...borrowing
      .filter((b) => b.status === "lent" && (b.asked_back || (b.due_on != null && b.due_on <= addDays(today, DUE_SOON_DAYS))))
      .map((loan) => ({ kind: "return" as const, loan })),
  ];
}

export function requestLine(item: Extract<LoanInboxItem, { kind: "request" }>): string {
  const more = item.more > 0 ? `, and ${item.more} more waiting` : "";
  return `${firstName(item.request.person)} would like to borrow it${more}`;
}

export function returnLine(loan: Borrowing, today: string): string {
  const owner = firstName(loan.owner);
  if (loan.asked_back) return `${owner} asked for it back`;
  if (!loan.due_on) return `Borrowed from ${owner}`;
  return loan.due_on < today ? `Was due back to ${owner} ${loanDay(loan.due_on, today)}` : `Goes back to ${owner} by ${loanDay(loan.due_on, today)}`;
}

/** The slim row on Social > Friends that opens the shelf. */
export function lendingRowText(copies: FriendCopy[]): { title: string; detail: string } {
  const ready = copies.filter((c) => c.state === "home" && !c.my_request).length;
  return {
    title: "Friends' lending shelf",
    detail: ready > 0 ? `${ready} you can borrow now` : copies.length > 0 ? `${copies.length} lent out, with a waitlist` : "Borrow paper books and comics",
  };
}

/** How long each reader has it: "4 weeks each". */
export function lendingTime(days: number | null): string {
  return days ? `${days / 7} weeks each` : "No return date";
}

/** Who has it now, at the top of a copy's waitlist; null while it's free to ask for. */
export function waitlistNow(copy: FriendCopy, today: string): { person: NotePerson | null; title: string; detail: string } | null {
  if (copy.state === "home") return null;
  if (copy.state === "kept") return { person: copy.owner, title: `${firstName(copy.owner)} has it now`, detail: "Keeping it for a while. You can still join the waitlist." };
  const due = copy.due_on && copy.due_on >= today ? `due back ${loanDay(copy.due_on, today)}` : null;
  const place = copy.percent != null && copy.percent > 0 && copy.percent < 100 ? `${percentText(copy.percent)} in` : null;
  const line = [place, due].filter(Boolean).join(", ");
  return {
    person: copy.holder,
    title: `${firstName(copy.holder)} has it now`,
    detail: line ? line[0].toUpperCase() + line.slice(1) : dueLine(null, today),
  };
}

/** "Ebook and audiobook". */
export function freeFormats(b: Pick<FreeBook, "ebook" | "audiobook">): string {
  return b.ebook && b.audiobook ? "Ebook and audiobook" : b.audiobook ? "Audiobook" : "Ebook";
}

/** What the database refused, in words: its own hint, or a plain "try again". */
export function loanError(error: { message?: string; hint?: string | null } | null | undefined): string {
  return error?.message?.startsWith("loan_") && error.hint ? error.hint : "That didn't go through. Try again.";
}
