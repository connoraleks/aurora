/**
 * Reading an audiobook player screenshot (Audible and players laid out like it).
 *
 * OCR gives lines of text, top to bottom. The player shows the chapter title, time into the
 * chapter ("14:03"), time left in the chapter ("-22:41") and, under the bar, the time left in
 * the whole book ("8h 3m left"), sometimes with a speed ("1.5x"). Everything here is a guess
 * the reader confirms before saving. Mirrored in the iPhone app's Domain/PlayerScreenshot.swift.
 */

import { chapterKey, type Chapter } from "./chapters";

export interface PlayerReading {
  chapterTitle: string | null;
  /** Index into the merged chapter list, when the title matched one. */
  chapterIndex: number | null;
  chapterElapsed: number | null;
  chapterLeft: number | null;
  bookLeft: number | null;
  speed: number | null;
}

const CLOCK = /^(\d{1,2}):(\d{2})(?::(\d{2}))?$/;

function clockSeconds(text: string): number | null {
  const m = CLOCK.exec(text);
  if (!m) return null;
  const [a, b, c] = [Number(m[1]), Number(m[2]), m[3] == null ? null : Number(m[3])];
  if (b >= 60 || (c != null && c >= 60)) return null;
  // m:ss inside a chapter, h:mm:ss for long ones.
  return c == null ? a * 60 + b : a * 3600 + b * 60 + c;
}

const BOOK_LEFT =
  /(?:(\d+)\s*(?:h|hr|hrs|hours?)\b\.?\s*)?(?:(\d+)\s*(?:m|min|mins|minutes?)\b\.?\s*)?left/gi;

const CHAPTERISH = /^(?:\S{1,2}\s+)?[^\p{L}\p{N}]*((?:chapter|ch\.?|part|book|prologue|epilogue|introduction|preface|interlude|afterword|opening credits|end credits)\b.*)$/iu;

/** The chapter part of a line, without the list icon OCR may read in front of it ("≡: Chapter 52"). */
function chapterText(line: string): string | null {
  return CHAPTERISH.exec(line)?.[1] ?? null;
}

export function readPlayerText(text: string, chapters: Chapter[] = []): PlayerReading {
  const lines = text
    .split(/\r?\n/)
    .map((l) =>
      l
        .replace(/[—–−]/g, "-")
        .replace(/\s+/g, " ")
        .trim()
        // Audible draws the chapter's time left as "- 22:09".
        .replace(/(^|\s)-\s+(?=\d)/g, "$1-"),
    )
    .filter(Boolean);

  let bookLeft: number | null = null;
  let speed: number | null = null;
  let bookLeftLine = -1;
  // Clock tokens in order: {seconds, negative, line}.
  const clocks: { seconds: number; negative: boolean; line: number }[] = [];

  lines.forEach((line, i) => {
    for (const left of line.matchAll(BOOK_LEFT)) {
      if ((left[1] || left[2]) && bookLeft == null) {
        bookLeft = Number(left[1] ?? 0) * 3600 + Number(left[2] ?? 0) * 60;
        bookLeftLine = i;
      }
    }
    const sp = /(?:^|\s|\()(\d(?:[.,]\d{1,2})?)\s*[x×](?![a-z0-9])/i.exec(line);
    if (sp && speed == null) {
      const v = Number(sp[1].replace(",", "."));
      if (v >= 0.5 && v <= 3.5) speed = v;
    }
    for (const token of line.split(" ")) {
      const neg = /^[-−]/.test(token);
      const bare = token.replace(/^[-−]/, "");
      let secs = clockSeconds(bare);
      // OCR can garble the last digit of "-22:09" ("-22:0ął"): the tens are enough to within 5s.
      const garbled = neg && secs == null ? /^(\d{1,2}):([0-5])\D{1,3}$/.exec(bare) : null;
      if (garbled) secs = Number(garbled[1]) * 60 + Number(garbled[2]) * 10 + 5;
      if (secs != null) clocks.push({ seconds: secs, negative: neg, line: i });
    }
  });

  // The time left in the chapter is the negative clock; time into it is the plain clock
  // nearest to it (the status bar clock at the top is further away).
  const negIdx = clocks.findIndex((c) => c.negative);
  let chapterLeft: number | null = null;
  let chapterElapsed: number | null = null;
  if (negIdx >= 0) {
    chapterLeft = clocks[negIdx].seconds;
    const neg = clocks[negIdx];
    const plain = clocks.filter((c) => !c.negative).sort((a, b) => Math.abs(a.line - neg.line) - Math.abs(b.line - neg.line));
    if (plain.length && Math.abs(plain[0].line - neg.line) <= 2) chapterElapsed = plain[0].seconds;
  }
  // No readable minus sign: the times share a row with the book's time left, elapsed first.
  if (chapterElapsed == null && bookLeftLine >= 0) {
    const row = clocks.filter((c) => c.line === bookLeftLine && !c.negative);
    if (row.length) chapterElapsed = row[0].seconds;
    if (chapterLeft == null && row.length >= 2) chapterLeft = row[row.length - 1].seconds;
  }

  // Chapter: a line matching a known chapter title beats a line that merely looks like one.
  let chapterIndex: number | null = null;
  let chapterTitle: string | null = null;
  if (chapters.length) {
    const byKey = new Map<string, Chapter>();
    for (const c of chapters) if (!byKey.has(chapterKey(c.title))) byKey.set(chapterKey(c.title), c);
    // A bare number ("50") is usually the status bar's battery or a time, never trusted.
    for (const line of lines.filter((l) => !/^[\d:%]+$/.test(l))) {
      const exact = chapters.find((c) => c.title.toLowerCase() === line.toLowerCase());
      const text = chapterText(line);
      const hit = exact ?? (text ? byKey.get(chapterKey(text)) : undefined);
      if (hit) {
        chapterIndex = hit.index;
        chapterTitle = hit.title;
        break;
      }
    }
  }
  if (chapterTitle == null) {
    for (const l of lines) {
      const text = chapterText(l);
      if (text) {
        chapterTitle = text.slice(0, 200);
        break;
      }
    }
  }

  return { chapterTitle, chapterIndex, chapterElapsed, chapterLeft, bookLeft, speed };
}

/**
 * Best position from a reading: the whole book's time left is the most reliable (Audible
 * shows it scaled by playback speed, so it is scaled back), then chapter plus time into it.
 * Returns seconds into the audiobook, or null when there isn't enough to go on.
 */
export function audioPositionFromReading(reading: PlayerReading, chapters: Chapter[], totalSeconds: number | null): number | null {
  if (reading.bookLeft != null && totalSeconds) {
    const left = Math.round(reading.bookLeft * (reading.speed ?? 1));
    if (left <= totalSeconds) return totalSeconds - left;
  }
  const c = reading.chapterIndex != null ? chapters[reading.chapterIndex] : null;
  if (c?.audioStart != null) {
    if (reading.chapterElapsed != null) return c.audioStart + reading.chapterElapsed;
    if (reading.chapterLeft != null && c.audioEnd != null) return Math.max(c.audioStart, c.audioEnd - reading.chapterLeft);
    return c.audioStart;
  }
  return null;
}
