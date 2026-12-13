import "server-only";

import { AsyncLocalStorage } from "node:async_hooks";
import { SUPPORT_EMAIL } from "@/domain/site";

/**
 * Every request the server makes to Open Library goes through here, so we stay a polite
 * client. Open Library slows down or refuses clients that send bursts, and when that
 * happened every lookup (search, cover art, imports) timed out together.
 *
 * - Requests a reader is waiting on go first, a few at a time.
 * - Background work (cover picks after a search, filling the title index) goes one request
 *   at a time with a pause between, and stops for a while when Open Library says slow down.
 * - We say who we are, with a contact address, as Open Library asks of regular API users;
 *   identified apps get a higher request allowance. OPEN_LIBRARY_CONTACT overrides the address.
 */

const MAX_ACTIVE = 4;
const BACKGROUND_GAP_MS = 400;
const COOL_OFF_MS = 30_000;

const background = new AsyncLocalStorage<boolean>();

/** Run work nobody is waiting on: its Open Library requests queue up behind readers'. */
export function inBackground<T>(work: () => Promise<T>): Promise<T> {
  return background.run(true, work);
}

export function catalogUserAgent(): string {
  // The contact address is the app's public support address (Connor's choice, 2026-12-13).
  const contact = process.env.OPEN_LIBRARY_CONTACT?.trim() || SUPPORT_EMAIL;
  return `BookWorms/1.0 (+https://bookworms.live; ${contact})`;
}

let active = 0;
const waiting: (() => void)[] = [];
let backgroundQueue: Promise<void> = Promise.resolve();
let coolUntil = 0;

async function takeSlot() {
  if (active < MAX_ACTIVE) {
    active += 1;
    return;
  }
  // The slot is handed over by whoever finishes, so the count stays the same.
  await new Promise<void>((resolve) => waiting.push(resolve));
}

function giveSlot() {
  const next = waiting.shift();
  if (next) next();
  else active -= 1;
}

async function request(url: string, timeoutMs: number, revalidate: number): Promise<unknown> {
  await takeSlot();
  try {
    const res = await fetch(url, {
      // Starts once the request is actually sent, not while it waits its turn.
      signal: AbortSignal.timeout(timeoutMs),
      headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
      next: { revalidate },
    });
    if (res.status === 429 || res.status === 503) coolUntil = Date.now() + COOL_OFF_MS;
    if (!res.ok) throw new Error(`${new URL(url).host} responded ${res.status}`);
    return await res.json();
  } finally {
    giveSlot();
  }
}

/** GET a JSON document from Open Library (cached for a day unless told otherwise). */
export async function openLibraryJson(url: string, options: { timeoutMs?: number; revalidate?: number } = {}): Promise<unknown> {
  const { timeoutMs = 6000, revalidate = 86_400 } = options;
  if (!background.getStore()) return request(url, timeoutMs, revalidate);

  const before = backgroundQueue;
  let done!: () => void;
  backgroundQueue = new Promise<void>((resolve) => (done = resolve));
  await before;
  try {
    if (Date.now() < coolUntil) throw new Error("openlibrary.org asked us to slow down");
    return await request(url, timeoutMs, revalidate);
  } finally {
    setTimeout(done, BACKGROUND_GAP_MS);
  }
}
