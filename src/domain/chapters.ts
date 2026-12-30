/**
 * Chapters as the common language between formats.
 *
 * A book can have a text chapter list (where each chapter starts, as a percent of the text)
 * and an audio chapter list (where each starts in the audiobook, in seconds). Matching the two
 * by title turns "Chapter 12, 14:03 in" into the same spot as "page 210", and back, more
 * accurately than a straight time ratio: audiobooks open with credits, and narration speed
 * drifts from chapter to chapter.
 *
 * Pure TypeScript, mirrored in the iPhone app's Domain/Chapters.swift.
 */

import { clampPercent } from "./progress";

export interface TextChapter {
  title: string;
  /** Percent of the text where the chapter starts. */
  startPercent: number;
}

export interface AudioChapter {
  title: string;
  startSeconds: number;
}

export interface ChapterLists {
  text: TextChapter[];
  audio: AudioChapter[];
  /** Runtime of the audiobook edition the audio list belongs to. */
  audioSeconds: number | null;
}

/** One entry in the merged list readers pick from. */
export interface Chapter {
  index: number;
  title: string;
  startPercent: number;
  endPercent: number;
  /** Where it starts and ends in the audiobook, when the audio list has it. */
  audioStart: number | null;
  audioEnd: number | null;
}

const NUMBER_WORDS: Record<string, number> = {
  zero: 0, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10,
  eleven: 11, twelve: 12, thirteen: 13, fourteen: 14, fifteen: 15, sixteen: 16, seventeen: 17, eighteen: 18, nineteen: 19,
};
const TENS: Record<string, number> = { twenty: 20, thirty: 30, forty: 40, fifty: 50, sixty: 60, seventy: 70, eighty: 80, ninety: 90 };

function wordsToNumber(words: string): number | null {
  const parts = words.split(/[\s-]+/).filter(Boolean);
  if (parts.length === 0 || parts.length > 2) return null;
  if (parts.length === 1) return NUMBER_WORDS[parts[0]] ?? TENS[parts[0]] ?? null;
  const tens = TENS[parts[0]];
  const ones = NUMBER_WORDS[parts[1]];
  return tens != null && ones != null && ones < 10 ? tens + ones : null;
}

function romanToNumber(text: string): number | null {
  if (!/^[ivxlc]+$/.test(text)) return null;
  const v: Record<string, number> = { i: 1, v: 5, x: 10, l: 50, c: 100 };
  let total = 0;
  for (let i = 0; i < text.length; i++) {
    const cur = v[text[i]];
    const next = v[text[i + 1]] ?? 0;
    total += cur < next ? -cur : cur;
  }
  return total > 0 ? total : null;
}

/**
 * A key that the same chapter gets in an EPUB contents list and in Audible's chapter list:
 * "Chapter 12", "12", "CHAPTER TWELVE" and "12. The Storm" all become "ch:12"; anything else is
 * its lower-cased words ("prologue", "epilogue").
 */
export function chapterKey(title: string): string {
  const t = title
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/[^a-z0-9\s-]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  const prefixed = /^(?:chapter|ch|chap)\s+(.+)$/.exec(t);
  const rest = prefixed ? prefixed[1] : t;
  const digits = /^(\d+)\b/.exec(rest);
  if (digits) return `ch:${Number(digits[1])}`;
  if (!prefixed) {
    const word = wordsToNumber(t);
    return word != null ? `ch:${word}` : t;
  }
  {
    const words = rest.split(" ");
    for (const n of [2, 1]) {
      const num = wordsToNumber(words.slice(0, n).join(" "));
      if (num != null) return `ch:${num}`;
    }
    const roman = romanToNumber(words[0]);
    if (roman != null) return `ch:${roman}`;
  }
  return t;
}

/** What may stand around a chapter's number: "1.", "(IV)", "- 3 -". */
const AROUND_NUMBER = /^[\s\u200b\ufeff.:()[\]*•#\-–—]+|[\s\u200b\ufeff.:()[\]*•#\-–—]+$/g;
const ROMAN_NUMERAL = /^(?=.)c{0,3}(?:xc|xl|l?x{0,3})(?:ix|iv|v?i{0,3})$/;

type NumberStyle = "digits" | "roman" | "words";

/**
 * A title that is only a number: "12", "IV.", "Twenty-one". Not a year ("1921"), and not a
 * name that happens to be spelled like a numeral ("Vi", "Liv").
 */
function onlyNumber(title: string): { style: NumberStyle; value: number; text: string } | null {
  const t = title.replace(AROUND_NUMBER, "");
  if (/^[0-9]{1,3}$/.test(t)) return { style: "digits", value: Number(t), text: String(Number(t)) };
  const lower = t.toLowerCase();
  if ((t === lower || t === t.toUpperCase()) && ROMAN_NUMERAL.test(lower)) {
    return { style: "roman", value: romanToNumber(lower)!, text: t.toUpperCase() };
  }
  const value = wordsToNumber(lower);
  if (value == null) return null;
  return { style: "words", value, text: lower.replace(/(^|[\s-])([a-z])/g, (_, before: string, letter: string) => before + letter.toUpperCase()) };
}

/** A chapter's name on its own: "I" is "Chapter I", anything that isn't only a number stays. */
export function chapterName(title: string): string {
  const number = onlyNumber(title);
  return number ? `Chapter ${number.text}` : title;
}

/**
 * The names of a book's chapters as readers see them. Many books call their chapters only "I"
 * or "12", which says nothing away from the page, so those become "Chapter I". The whole list
 * decides, because a bare number isn't always a chapter:
 *  - beside "Chapter 1", "Chapter 2" it is a part, or a section inside a chapter;
 *  - with two kinds of bare numbers, or "1. The Storm" beside "I", the commoner kind is the
 *    chapters and the other the parts;
 *  - lettered sections (A, B, C) make "I" and "C" letters;
 *  - numbers that count down (The Lincoln Highway's days, Ten to One) aren't chapter numbers.
 */
export function chapterNames(titles: string[]): string[] {
  const numbers = titles.map(onlyNumber);
  const others = titles.filter((_, i) => !numbers[i]).map((t) => t.trim());
  if (others.some((t) => /^(?:chapter|chap|ch)\b/i.test(t) && chapterKey(t).startsWith("ch:"))) return titles;
  const isLettered = others.some((t) => /^[a-z]$/i.test(t));
  const { style, values } = (["digits", "words", "roman"] as const)
    .map((style) => ({ style, values: numbers.flatMap((n) => (n?.style === style ? [n.value] : [])) }))
    .reduce((most, next) => (next.values.length > most.values.length ? next : most));
  if (values.length === 0 || values[0] > values[values.length - 1]) return titles;
  if (style === "roman" && isLettered) return titles;
  if (others.filter((t) => chapterKey(t).startsWith("ch:")).length >= values.length) return titles;
  return titles.map((t, i) => (numbers[i]?.style === style ? `Chapter ${numbers[i].text}` : t));
}

/**
 * Pair text chapters with audio chapters by key, keeping order (a match is only taken if it
 * comes after the previous one). Returns, for each text chapter, the index of its audio
 * chapter or -1.
 */
function matchChapters(text: TextChapter[], audio: AudioChapter[]): number[] {
  const keys = audio.map((a) => chapterKey(a.title));
  let from = 0;
  return text.map((t) => {
    const key = chapterKey(t.title);
    for (let j = from; j < keys.length; j++) {
      if (keys[j] === key) {
        from = j + 1;
        return j;
      }
    }
    return -1;
  });
}

function named<T extends { title: string }>(chapters: T[]): T[] {
  const names = chapterNames(chapters.map((c) => c.title));
  return chapters.map((c, i) => ({ ...c, title: names[i] }));
}

/**
 * The list readers pick from. The text list wins when there is one (it is what page readers
 * see), with audio positions attached where titles match. Without a text list, the audio list
 * stands in, placed by time. Titles come out as chapterNames gives them, so nothing that shows
 * a chapter from this list has to think of it.
 */
export function mergeChapters(lists: ChapterLists): Chapter[] {
  const { audioSeconds } = lists;
  const [text, audio] = [named(lists.text), named(lists.audio)];
  const audioEnd = (j: number) => (j + 1 < audio.length ? audio[j + 1].startSeconds : audioSeconds);

  if (text.length > 0) {
    const match = audio.length > 0 && audioSeconds ? matchChapters(text, audio) : text.map(() => -1);
    return text.map((t, i) => ({
      index: i,
      title: t.title,
      startPercent: clampPercent(t.startPercent),
      endPercent: i + 1 < text.length ? clampPercent(text[i + 1].startPercent) : 100,
      audioStart: match[i] >= 0 ? audio[match[i]].startSeconds : null,
      audioEnd: match[i] >= 0 ? audioEnd(match[i]) : null,
    }));
  }
  if (audio.length > 0 && audioSeconds) {
    return audio.map((a, i) => ({
      index: i,
      title: a.title,
      startPercent: clampPercent((a.startSeconds / audioSeconds) * 100),
      endPercent: i + 1 < audio.length ? clampPercent((audio[i + 1].startSeconds / audioSeconds) * 100) : 100,
      audioStart: a.startSeconds,
      audioEnd: audioEnd(i),
    }));
  }
  return [];
}

/** The chapter a percent falls in. */
export function chapterAt<T extends { startPercent: number }>(chapters: T[], percent: number): T | null {
  if (chapters.length === 0) return null;
  let found = chapters[0];
  for (const c of chapters) {
    if (c.startPercent <= percent) found = c;
    else break;
  }
  return found;
}

/** A spot inside a chapter (0 = its start, 1 = its end) as a percent of the book. */
export function percentInChapter(chapter: Chapter, fraction: number): number {
  const f = Math.min(1, Math.max(0, fraction));
  return clampPercent(chapter.startPercent + f * (chapter.endPercent - chapter.startPercent));
}

/**
 * Whether a listener's audiobook is the edition the chapter times came from. Different
 * narrations of one book can differ by hours, so chapter times only apply within 3%.
 */
export function sameAudioEdition(bookAudioSeconds: number | null, listenerSeconds: number | null): boolean {
  if (!bookAudioSeconds) return false;
  if (!listenerSeconds) return true;
  return Math.abs(bookAudioSeconds - listenerSeconds) / bookAudioSeconds <= 0.03;
}

/**
 * An audiobook position as a percent of the book. Inside a matched chapter it lands at the same
 * fraction of that chapter in the text; otherwise (credits, no chapters) it's a time ratio.
 */
export function percentFromAudio(chapters: Chapter[], positionSeconds: number, totalSeconds: number): number {
  for (const c of chapters) {
    if (c.audioStart == null || c.audioEnd == null) continue;
    if (positionSeconds >= c.audioStart && positionSeconds < c.audioEnd) {
      return percentInChapter(c, (positionSeconds - c.audioStart) / Math.max(1, c.audioEnd - c.audioStart));
    }
  }
  return clampPercent((positionSeconds / totalSeconds) * 100);
}

/** The inverse: where a percent of the book falls in the audiobook, in seconds. */
export function audioFromPercent(chapters: Chapter[], percent: number, totalSeconds: number): number {
  const c = chapterAt(chapters, percent);
  if (c && c.audioStart != null && c.audioEnd != null && c.endPercent > c.startPercent) {
    const f = (percent - c.startPercent) / (c.endPercent - c.startPercent);
    return Math.round(c.audioStart + Math.min(1, Math.max(0, f)) * (c.audioEnd - c.audioStart));
  }
  return Math.round((percent / 100) * totalSeconds);
}

/** Position from a chapter plus time into it (or time left in it), for listeners. */
export function percentFromChapterTime(
  chapter: Chapter,
  time: { elapsed: number } | { left: number },
  fallbackChapterSeconds?: number,
): number {
  const length = chapter.audioStart != null && chapter.audioEnd != null ? chapter.audioEnd - chapter.audioStart : fallbackChapterSeconds;
  if (!length || length <= 0) return chapter.startPercent;
  const elapsed = "elapsed" in time ? time.elapsed : length - time.left;
  return percentInChapter(chapter, elapsed / length);
}

/** How someone else's position reads in your format: "Ch. 12 · about p. 210 in your copy". */
export function describeInMyFormat(
  percent: number,
  opts: {
    chapters: Chapter[];
    /** The viewer's own position: chapter names past it are hidden to avoid spoilers. */
    viewerPercent: number;
    viewerFormat: "physical" | "ebook" | "audiobook" | null;
    viewerPages: number | null;
    viewerSeconds: number | null;
  },
): string | null {
  const p = clampPercent(percent);
  if (p <= 0 || p >= 100) return null;
  const parts: string[] = [];
  const c = chapterAt(opts.chapters, p);
  if (c) {
    const ahead = c.startPercent > opts.viewerPercent;
    parts.push(ahead ? `Ch. ${c.index + 1} of ${opts.chapters.length}` : shortTitle(c));
  }
  if (opts.viewerFormat === "audiobook" && opts.viewerSeconds) {
    const left = opts.viewerSeconds - audioFromPercent(opts.chapters, p, opts.viewerSeconds);
    parts.push(`about ${formatHm(left)} left in yours`);
  } else if (opts.viewerFormat !== "audiobook" && opts.viewerPages) {
    parts.push(`about p. ${Math.max(1, Math.round((p / 100) * opts.viewerPages))} in yours`);
  }
  return parts.length ? parts.join(" · ") : null;
}

function shortTitle(c: Chapter): string {
  const key = chapterKey(c.title);
  if (key.startsWith("ch:")) return `Ch. ${key.slice(3)}`;
  return c.title.length > 28 ? `${c.title.slice(0, 27)}…` : c.title;
}

function formatHm(seconds: number): string {
  const s = Math.max(0, Math.round(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  return h > 0 ? `${h}h ${m}m` : `${m}m`;
}

// ---------------------------------------------------------------------------
// Typing a chapter list in
// ---------------------------------------------------------------------------

/**
 * Parse a typed chapter list, one chapter per line. Text lists take a percent or a page
 * ("Chapter 3 | 12%", "Chapter 3 | p. 40" with totalPages); audio lists take a start time
 * ("Chapter 3 | 1:02:03" or "Chapter 3 1:02:03"). A line with no position gets none and is
 * spread evenly between its neighbours.
 */
export function parseChapterLines(
  kind: "text" | "audio",
  input: string,
  totalPages: number | null = null,
): { chapters: { title: string; start: number }[] } | { error: string } {
  const lines = input.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  if (lines.length === 0) return { chapters: [] };
  if (lines.length > 1000) return { error: "That's more than 1000 chapters." };
  const raw: { title: string; start: number | null }[] = [];
  for (const [i, line] of lines.entries()) {
    // A real chapter line is short; never run the patterns below over a long one.
    const m =
      line.length > 300
        ? null
        : kind === "audio"
        ? /^(.*?)[\s|,\t]+(\d{1,3}:\d{2}(?::\d{2})?)$/.exec(line)
        : /^(.*?)[\s|,\t]+(?:(\d+(?:\.\d+)?)\s*%|p(?:age|\.)?\s*(\d+))$/i.exec(line);
    if (!m) {
      raw.push({ title: line.slice(0, 200), start: i === 0 ? 0 : null });
      continue;
    }
    const title = m[1].replace(/[|,\s]+$/, "").trim() || `Chapter ${i + 1}`;
    let start: number;
    if (kind === "audio") {
      const parts = m[2].split(":").map(Number);
      start = parts.length === 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2] : parts[0] * 3600 + parts[1] * 60;
    } else if (m[2] != null) {
      start = Number(m[2]);
      if (start > 100) return { error: `Line ${i + 1}: a percent can't be over 100.` };
    } else {
      if (!totalPages) return { error: "Add how many pages your copy has to place chapters by page." };
      start = ((Number(m[3]) - 1) / totalPages) * 100;
      if (start > 100) return { error: `Line ${i + 1}: that page is past the end of the book.` };
    }
    raw.push({ title: title.slice(0, 200), start });
  }
  if (kind === "audio" && raw.some((r) => r.start == null)) {
    return { error: "Give every audio chapter a start time, like Chapter 3 | 1:02:03." };
  }
  // Spread unplaced text chapters evenly between known starts.
  const out = raw.map((r) => r.start);
  for (let i = 0; i < out.length; i++) {
    if (out[i] != null) continue;
    let j = i;
    while (j < out.length && out[j] == null) j++;
    const lo = out[i - 1] ?? 0;
    const hi = j < out.length ? out[j]! : 100;
    for (let k = i; k < j; k++) out[k] = lo + ((hi - lo) * (k - i + 1)) / (j - i + 1);
    i = j - 1;
  }
  for (let i = 1; i < out.length; i++) {
    if (out[i]! < out[i - 1]!) return { error: `Line ${i + 1} starts before the chapter above it.` };
  }
  return {
    chapters: raw.map((r, i) => ({ title: r.title, start: kind === "audio" ? out[i]! : Math.round(out[i]! * 1000) / 1000 })),
  };
}

/** Entries in a chapter list that aren't chapters: credits, part headings, picture descriptions, notes about the book. */
const NOT_A_CHAPTER =
  /^(?:(?:opening|closing|end|beginning)\s+credits?|credits|dedication|epigraph|copyright|title\s+page|(?:table\s+of\s+)?contents|cover|also\s+by\b.*|praise\s+for\b.*|(?:a\s+)?preview\b.*|sneak\s+peek\b.*|acknowledge?ments?|about\s+the\s+(?:authors?|narrators?|illustrators?|translators?)\b.*|illustration(?:\s+description)?s?|.*\bcontinued|(?:part|book|section|act|volume)\s+(?:\d+|[ivxlc]+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|the\s+(?:first|second|third|fourth|fifth|last|final))(?:\s*[:.\-–—].*)?)$/;

/**
 * How many chapters to say a book has ("41 chapters"). An audiobook's list also holds credits,
 * part headings, "Illustration Description" and "Chapter 24 continued" (Yumi and the Nightmare
 * Painter: 77 entries, 41 chapters). When most of what's left is numbered, that's the distinct
 * numbers; otherwise every entry that is left (named chapters, prologues). Null when none.
 */
export function chapterCount(titles: string[]): number | null {
  const plain = (t: string) =>
    t
      .toLowerCase()
      .normalize("NFKD")
      .replace(/[̀-ͯ]/g, "")
      .replace(/[^a-z0-9\s:.\-–—]/g, " ")
      .replace(/\s+/g, " ")
      .trim();
  const content = titles.filter((t) => !NOT_A_CHAPTER.test(plain(t)));
  // Only headings (a book in five parts, say): count those rather than nothing.
  const counted = content.length > 0 ? content : titles.filter((t) => !/^(?:.*credits?|dedication|acknowledge?ments?|about the\b.*|(?:a )?preview\b.*|sneak peek\b.*)$/.test(plain(t)));
  if (counted.length === 0) return null;
  const numbers = new Set(counted.map(chapterKey).filter((k) => k.startsWith("ch:")));
  return numbers.size * 2 >= counted.length ? numbers.size : counted.length;
}
