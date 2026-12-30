/**
 * Reading an audiobook player screenshot (Audible and players laid out like it).
 *
 * OCR gives lines of text, top to bottom. The player shows the chapter title, time into the
 * chapter ("14:03"), time left in the chapter ("-22:41") and, under the bar, the time left in
 * the whole book ("8h 3m left"), sometimes with a speed ("1.5x"). Everything here is a guess
 * the reader confirms before saving. Mirrored in the iPhone app's ios/Shared/PlayerScreenshot.swift.
 */

import { chapterKey, chapterName, type Chapter } from "./chapters";

export interface PlayerReading {
  chapterTitle: string | null;
  /** Index into the merged chapter list, when the title matched one. */
  chapterIndex: number | null;
  chapterElapsed: number | null;
  chapterLeft: number | null;
  bookLeft: number | null;
  speed: number | null;
}

/**
 * Makes a picture easier to read, in place: gray, dark on light, and stretched for contrast.
 * Player screens are usually light text on a dark cover-colored background, which OCR reads poorly.
 * `px` is what a canvas gives: four numbers a dot, red, green, blue and one that stays.
 */
export function clearPicture(px: Uint8ClampedArray): void {
  let sum = 0;
  for (let i = 0; i < px.length; i += 4) {
    const gray = 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];
    px[i] = gray;
    sum += gray;
  }
  const invert = sum / (px.length / 4) < 128;
  for (let i = 0; i < px.length; i += 4) {
    const v = invert ? 255 - px[i] : px[i];
    px[i] = px[i + 1] = px[i + 2] = Math.max(0, Math.min(255, (v - 128) * 1.6 + 128));
  }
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

// Audible leaves out a part that is zero, and shows seconds when the minutes are: "6h 5s left".
const BOOK_LEFT =
  /(?:(\d+)\s*(?:h|hr|hrs|hours?)\b\.?\s*)?(?:(\d+)\s*(?:m|min|mins|minutes?)\b\.?\s*)?(?:(\d+)\s*(?:s|sec|secs|seconds?)\b\.?\s*)?left/gi;

const CHAPTERISH = /^(?:\S{1,2}\s+)?[^\p{L}\p{N}]*((?:chapter|ch\.?|part|book|prologue|epilogue|introduction|preface|interlude|afterword|opening credits|end credits)\b.*)$/iu;

/** The chapter part of a line, without the list icon OCR may read in front of it ("≡: Chapter 52"). */
function chapterText(line: string): string | null {
  return CHAPTERISH.exec(line)?.[1] ?? null;
}

function firstOf<T, R>(items: T[], find: (item: T) => R | null | undefined): R | undefined {
  for (const item of items) {
    const found = find(item);
    if (found != null) return found;
  }
  return undefined;
}

/** One text row, with a tab wherever two words stand well apart (more than twice their height). */
export function rowText(words: { text: string; x0: number; x1: number; height: number }[]): string {
  return words
    .map((w, i) => {
      const before = words[i - 1];
      if (!before) return w.text;
      return (w.x0 - before.x1 > 2 * Math.max(w.height, before.height) ? "\t" : " ") + w.text;
    })
    .join("");
}

function tidy(text: string): string {
  return (
    text
      .replace(/[—–−]/g, "-")
      .replace(/\s+/g, " ")
      .trim()
      // Audible draws the chapter's time left as "- 22:09".
      .replace(/(^|\s)-\s+(?=\d)/g, "$1-")
  );
}

/**
 * The text is one row per line, with tabs between things that stand apart on the same row. In
 * Audible's wide layout (an unfolded or sideways phone) the cover's words share a row with the
 * chapter: `"This novel leaves\tChapter XVI`.
 */
export function readPlayerText(text: string, chapters: Chapter[] = []): PlayerReading {
  const rows = text
    .split(/\r?\n/)
    .map((l) => ({ line: tidy(l), pieces: l.split("\t").map(tidy).filter(Boolean) }))
    .filter((r) => r.line);
  const lines = rows.map((r) => r.line);

  let bookLeft: number | null = null;
  let speed: number | null = null;
  let bookLeftLine = -1;
  // Clock tokens in order: {seconds, negative, line}.
  const clocks: { seconds: number; negative: boolean; line: number }[] = [];

  lines.forEach((line, i) => {
    for (const left of line.matchAll(BOOK_LEFT)) {
      if ((left[1] || left[2] || left[3]) && bookLeft == null) {
        bookLeft = Number(left[1] ?? 0) * 3600 + Number(left[2] ?? 0) * 60 + Number(left[3] ?? 0);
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
    const titled = (name: string) => chapters.find((c) => c.title.toLowerCase() === name.toLowerCase());
    const known = (piece: string, whole: boolean): Chapter | undefined => {
      // A bare number ("50") is usually the status bar's battery or a time, never trusted.
      if (/^[\d:%]+$/.test(piece)) return undefined;
      // Part of a row has to hold a word: a lone "II" there is the pause button, not a chapter.
      const exact = whole || /\p{L}{4}/u.test(piece) ? titled(piece) ?? titled(chapterName(piece)) : undefined;
      const text = chapterText(piece);
      return exact ?? (text ? byKey.get(chapterKey(text)) : undefined);
    };
    for (const { line, pieces } of rows) {
      const hit = known(line, true) ?? firstOf(pieces, (p) => known(p, false));
      if (hit) {
        chapterIndex = hit.index;
        chapterTitle = hit.title;
        break;
      }
    }
  }
  chapterTitle ??= firstOf(rows, ({ line, pieces }) => firstOf(pieces, chapterText) ?? chapterText(line))?.slice(0, 200) ?? null;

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
