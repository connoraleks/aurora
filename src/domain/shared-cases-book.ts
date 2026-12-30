import { byRecentActivity } from "./bookcase";
import { compactCount, headlineRating, pagesDelta } from "./book-page";
import {
  audioFromPercent,
  chapterAt,
  chapterKey,
  chapterNames,
  mergeChapters,
  percentFromAudio,
  percentFromChapterTime,
  percentInChapter,
  sameAudioEdition,
  type ChapterLists,
} from "./chapters";
import { COMIC_KIND_LABEL, COMIC_KINDS, collectsReadLine } from "./comics";
import { confettiPieces, FINISH_MOMENT_HINTS, FINISH_MOMENT_LABELS, FINISH_MOMENT_MS, FINISH_MOMENTS, parseFinishMoment, playsFinishMoment, stampDate } from "./finish-moment";
import { finishedLines } from "./finish-times";
import { GENRES, genreOf } from "./genres";
import { describeSeries } from "./hardcover";
import { ALSO_NAMES, BLOCKLIST, displayText } from "./moderation";
import { clearPicture, readPlayerText, rowText } from "./player-screenshot";
import { formatDuration, parseDuration, parseProgressEntry, toClock, type ProgressMode } from "./progress";
import { minutesText, timerClock, timerElapsedSeconds, timerLogFill, timerMinutes, TIMER_WORDS } from "./reading-timer";
import { MAX_MOODS, MOODS, MOODS_FULL, PACES, reviewShieldText, reviewWaitsText } from "./reviews";
import { bookSeries, seriesEdit, seriesOf, titleSeries, type SeriesSource } from "./series-shelf";
import { ask, type SharedCases } from "./shared-cases-ask";
import { movedNotice } from "./shelve";
import { describeFinish } from "./stats";

// The rules of a book's page, its log and its finish (shared-cases.ts says what these are for).

/** Ten hours with credits, a text list with a prologue, and the same with one list missing. */
const TEXT = [
  { title: "Prologue", startPercent: 0 },
  { title: "Chapter 1", startPercent: 5 },
  { title: "Chapter 2: The Storm", startPercent: 40 },
  { title: "Chapter 3", startPercent: 80 },
];
const AUDIO = [
  { title: "Opening Credits", startSeconds: 0 },
  { title: "Prologue", startSeconds: 120 },
  { title: "CHAPTER ONE", startSeconds: 2000 },
  { title: "Chapter II", startSeconds: 14000 },
  { title: "3", startSeconds: 30000 },
  { title: "End Credits", startSeconds: 35900 },
];
const LISTS: Record<string, ChapterLists> = {
  both: { text: TEXT, audio: AUDIO, audioSeconds: 36000 },
  textOnly: { text: TEXT, audio: [], audioSeconds: null },
  audioOnly: { text: [], audio: AUDIO, audioSeconds: 36000 },
  // Without the length nothing in the audio list can be placed.
  noLength: { text: TEXT, audio: AUDIO, audioSeconds: null },
  audioNoLength: { text: [], audio: AUDIO, audioSeconds: null },
  one: { text: [{ title: "All of it", startPercent: 0 }], audio: [], audioSeconds: null },
  none: { text: [], audio: [], audioSeconds: null },
  // The same number twice: the second is only taken after the first.
  twice: {
    text: [{ title: "1", startPercent: 0 }, { title: "2", startPercent: 30 }, { title: "1", startPercent: 60 }],
    audio: [{ title: "Chapter 1", startSeconds: 0 }, { title: "Chapter 2", startSeconds: 300.5 }, { title: "Chapter 1", startSeconds: 600 }],
    audioSeconds: 900,
  },
};
const MERGED = Object.fromEntries(Object.entries(LISTS).map(([name, lists]) => [name, mergeChapters(lists)]));

type ChapterQuestion =
  | { ask: "at" | "audio"; lists: string; percent: number }
  | { ask: "fromAudio"; lists: string; seconds: number; total: number }
  | { ask: "in"; lists: string; index: number; fraction: number }
  | { ask: "time"; lists: string; index: number; elapsed?: number; left?: number; length?: number };

function place(q: ChapterQuestion): number | null {
  const chapters = MERGED[q.lists];
  switch (q.ask) {
    case "at":
      return chapterAt(chapters, q.percent)?.index ?? null;
    case "audio":
      return audioFromPercent(chapters, q.percent, 36000);
    case "fromAudio":
      return percentFromAudio(chapters, q.seconds, q.total);
    case "in":
      return percentInChapter(chapters[q.index], q.fraction);
    case "time":
      return percentFromChapterTime(chapters[q.index], q.left != null ? { left: q.left } : { elapsed: q.elapsed ?? 0 }, q.length);
  }
}

interface LogQuestion {
  mode: ProgressMode;
  position: string;
  total: string | null;
}
const log = (mode: ProgressMode, total: string | null, ...positions: string[]): LogQuestion[] => positions.map((position) => ({ mode, position, total }));

/** The place alone: the iPhone app words its errors differently, and Android says the iPhone's. */
function loggedPlace(q: LogQuestion) {
  const entry = parseProgressEntry(q.mode, q.position, q.total);
  return "error" in entry ? null : entry;
}

const START = "2026-12-28T20:00:00.000Z";
const timed = (now: string, pausedAt: string | null = null, pausedSeconds = 0) => ({ startedAt: START, pausedAt, pausedSeconds, now });

const player = (chapters: string, ...lines: string[]) => ({ chapters, text: lines.join("\n") });
/** A numbered book of sixty, and one whose audio names are in Roman numbers. */
const PLAYER_CHAPTERS = {
  none: [],
  both: MERGED.both,
  numbered: mergeChapters({ text: Array.from({ length: 60 }, (_, i) => ({ title: String(i + 1), startPercent: (i * 100) / 60 })), audio: [], audioSeconds: null }),
  roman: mergeChapters({
    text: [],
    audio: [
      { title: "Chapter XV", startSeconds: 8329 },
      { title: "The Gaff", startSeconds: 8767 },
      { title: "Chapter XVI", startSeconds: 8770 },
      { title: "II", startSeconds: 9613 },
    ],
    audioSeconds: 30525,
  }),
};

const copy = (own: Partial<SeriesSource>, book: Partial<SeriesSource["book"]>): SeriesSource => ({ status: "reading", updated_at: START, ...own, book: { title: "A Book", ...book } });
const SERIES: SeriesSource[] = [
  copy({}, {}),
  copy({}, { title: "Words of Radiance (The Stormlight Archive, #2)" }),
  copy({}, { title: "Mistborn #2" }),
  copy({}, { title: "The Ending: Broken Earth, Book Three" }),
  copy({}, { title: "Golden Son", subtitle: "Book 2 of the Red Rising Saga" }),
  copy({}, { title: "A Memoir, Part of Me" }),
  copy({}, { title: "Golden Son", series_name: "Red Rising Saga", series_position: 2, series_count: 6 }),
  copy({}, { title: "Interlude", series_name: "The Series", series_position: 1.5 }),
  copy({}, { title: "Zero", series_name: " Red Rising ", series_position: 0 }),
  copy({ series_name: "" }, { series_name: "Red Rising", series_position: 2 }),
  copy({ series_name: "The Red Rising Series" }, { series_name: "Red Rising", series_position: 2, series_count: 6 }),
  copy({ series_name: "Mine", series_position: "2.5" }, { series_name: "Red Rising", series_position: 2 }),
  copy({ title_series: { name: "The Three-Body Problem", position: 1 } }, { title: "The Three-Body Problem" }),
  copy({}, { title: "Les Misérables", series_name: "Œuvres – été", series_position: 3 }),
];

const shelfBook = (id: string, title: string, authors: string[], series_name: string | null = null, series_position: number | null = null, own: string | null = null) => ({
  id,
  ...copy({ series_name: own }, { title, authors, series_name, series_position }),
});
const SHELVES = [
  // The first book of a series carries its name, and the catalog doesn't say.
  [shelfBook("a", "The Three-Body Problem", ["Cixin Liu"]), shelfBook("b", "The Dark Forest (The Three-Body Problem Series, #2)", ["Cixin Liu"])],
  // Two names for one series.
  [
    shelfBook("a", "The Three-Body Problem", ["Cixin Liu"], "Remembrance of Earth's Past", 1),
    shelfBook("b", "Death's End", ["Cixin Liu"], "Remembrance of Earth's Past", 3),
    shelfBook("c", "The Dark Forest", ["Cixin Liu"], "The Three-Body Problem", 2),
  ],
  // A number taken twice, another author, and a series somebody set themselves.
  [
    shelfBook("a", "Dune", ["Frank Herbert"], "Classics", 1),
    shelfBook("b", "Emma", ["Jane Austen"], "Classics", 2),
    shelfBook("c", "Dune Messiah", ["Frank Herbert"], "Dune", 2),
  ],
  [shelfBook("a", "Dune", ["Somebody Else"]), shelfBook("b", "Dune Messiah", ["Frank Herbert"], "Dune", 2)],
  [shelfBook("a", "Dune", ["Frank Herbert"], null, null, ""), shelfBook("b", "Dune Messiah", ["Frank Herbert"], "Dune", 2)],
  [shelfBook("a", "Dune", ["Frank Herbert"]), shelfBook("b", "Dune (1)", ["Frank Herbert"], "Dune", 1)],
];

type SeriesTyped = { copy: SeriesSource; name: string; position: string };
const inCatalog = copy({}, { title: "Golden Son", series_name: "Red Rising", series_position: 2 });
const typed = (source: SeriesSource, name: string, position: string): SeriesTyped => ({ copy: source, name, position });

const ratings = (bookWorms: [number | null, number] | null, openLibrary: [number, number] | null, google: [number, number] | null) => ({
  bookWorms: bookWorms && { average: bookWorms[0], ratingsCount: bookWorms[1] },
  openLibrary: openLibrary && { average: openLibrary[0], count: openLibrary[1] },
  google: google && { average: google[0], count: google[1] },
});

type NumbersQuestion =
  | { ask: "compact"; n: number }
  | { ask: "pages"; page: number | null; before: number | null }
  | { ask: "finished"; started: string | null; finished: string | null; days: string[]; day: string }
  | { ask: "minutes" | "clock" | "words" | "hourMinute"; n: number }
  | { ask: "stamp"; day: string }
  | { ask: "moved"; status: string }
  | { ask: "collects"; read: number; total: number };

function numbers(q: NumbersQuestion): string | null {
  switch (q.ask) {
    case "compact":
      return compactCount(q.n);
    case "pages":
      return pagesDelta(q.page, q.before);
    case "finished": {
      const { title, detail } = finishedLines(q.started, q.finished, q.days, q.day);
      return `${title} / ${detail}`;
    }
    case "minutes":
      return minutesText(q.n);
    case "clock":
      return timerClock(q.n);
    case "words":
      return formatDuration(q.n);
    case "hourMinute":
      return toClock(q.n);
    case "stamp":
      return stampDate(q.day);
    case "moved":
      return movedNotice(q.status);
    case "collects":
      return collectsReadLine(q.read, q.total);
  }
}

const estimate = (daysLeft: number | null, finishDate: string | null) => ({ remaining: "223 pages left", percentPerDay: 2, daysLeft, finishDate });
const active = (id: string, last_active_at: string | null, updated_at: string) => ({ id, last_active_at, updated_at });
const finish = (style: string, was: string | null, now: string | null, finishedOn: string | null, issue = false) => ({ style, was, now, finishedOn, today: "2026-12-28", issue });

export const BOOK_CASES: Record<string, SharedCases> = {
  durations: ask(
    "src/domain/progress.ts",
    ["1:02:03", "4:30", "6:12", "10:05", "3h 20m", "3h20m", "3H", "45m", " 6h 12m ", "4:75", "1:02:60", "", "90", "h", "a:b", "1:2:3:4", "0:00", "0m", "4:", "100:00"],
    parseDuration,
  ),

  "log-entry": ask(
    "src/domain/progress.ts",
    [
      ...log("percent", null, "", "0", "42", "42%", " 42.5 ", "100", "101", "-1", "abc"),
      ...log("page", "310", "", "0", "120", "310", "311", "12.5", "-3", "x"),
      ...log("page", "50000", "25000"),
      ...log("page", "50001", "1"),
      ...log("page", "0", "0"),
      ...log("page", "", "12"),
      ...log("page", "3", "1", "2"),
      ...log("time", "10:05", "", "0:00", "4:30", "10:05", "10:06", "4h 30m"),
      ...log("left", "10:05", "", "0:00", "6:12", "10:05", "10:06", "6h 12m"),
      ...log("left", "", "6:12"),
      ...log("left", "0:00", "0:00"),
    ],
    loggedPlace,
  ),

  "chapter-keys": ask(
    "src/domain/chapters.ts",
    ["Chapter 12", "CHAPTER TWELVE", "12", "12. The Storm", "Chapter 12: The Storm", "Ch. 12", "Chapter XII", "Twelve", "Chapter Twenty-One", "Twenty One Pilots", "Chapter One Hundred", "Chapter IIII Kings", "Chapter Mixed", "Opening Credits", "Épilogue", "", "—", "Chapter", "007", "Chapter 1: Chapter 2"],
    chapterKey,
  ),

  "chapter-names": ask(
    "src/domain/chapters.ts",
    [
      ["Introduction", "Stoner", "I", "II", "III"],
      ["Prologue", "1921", "One", "\u200bTwo", "1934", "TWENTY-ONE", "twenty two"],
      ["01", "2.", "- 3 -", "(4)", "10%", "1000"],
      ["i", "ii", "Vi", "Liv", "IIII", "XC"],
      ["I", "Chapter 1", "Chapter 2", "II"],
      ["Chapter 1", "One", "Two", "Three"],
      ["Ten", "Emmett", "Nine", "Duchess"],
      ["I", "1. The Storm", "2. The Calm", "II"],
      ["I", "1", "2", "II", "3"],
      ["A", "B", "C", "I"],
      ["", "—"],
      [],
    ],
    chapterNames,
  ),

  chapters: ask("src/domain/chapters.ts", Object.values(LISTS), mergeChapters),

  "chapter-places": ask<ChapterQuestion, { lists: ChapterLists; place: number | null }>(
    "src/domain/chapters.ts",
    [
      ...["both", "none", "audioOnly"].flatMap((lists) => [0, 4.99, 5, 39.99, 40, 80, 99.6, 100].map((percent) => ({ ask: "at", lists, percent }) as const)),
      ...["both", "none", "audioOnly"].flatMap((lists) => [0, 2.5, 5, 41.2, 60, 100].map((percent) => ({ ask: "audio", lists, percent }) as const)),
      ...["both", "none", "audioOnly"].flatMap((lists) => [0, 119, 120, 1999.5, 22000, 35950, 36000].map((seconds) => ({ ask: "fromAudio", lists, seconds, total: 36000 }) as const)),
      { ask: "fromAudio", lists: "both", seconds: 22000, total: 36500 },
      ...[-1, 0, 0.5, 1, 2].map((fraction) => ({ ask: "in", lists: "both", index: 2, fraction }) as const),
      { ask: "time", lists: "both", index: 2, elapsed: 8000 },
      { ask: "time", lists: "both", index: 2, left: 8000 },
      { ask: "time", lists: "both", index: 2, left: 99999 },
      { ask: "time", lists: "textOnly", index: 2, elapsed: 843 },
      { ask: "time", lists: "textOnly", index: 2, elapsed: 843, length: 2530 },
      { ask: "time", lists: "textOnly", index: 2, left: 843, length: 2530 },
      { ask: "time", lists: "textOnly", index: 2, elapsed: 843, length: 0 },
    ],
    (q) => ({ lists: LISTS[q.lists], place: place(q) }),
  ),

  "audio-editions": ask(
    "src/domain/chapters.ts",
    [[null, 36000], [36000, null], [36000, 0], [0, 36000], [36000, 37080], [36000, 37081], [36000, 34920], [36000, 42000]] as [number | null, number | null][],
    ([book, mine]) => sameAudioEdition(book, mine),
  ),

  "timer-elapsed": ask(
    "src/domain/reading-timer.ts",
    [
      timed("2026-12-28T20:00:00.000Z"),
      timed("2026-12-28T19:59:00.000Z"),
      timed("2026-12-28T20:25:29.900Z"),
      timed("2026-12-28T20:25:30.000Z", null, 90),
      timed("2026-12-28T23:00:00.000Z", "2026-12-28T20:10:00.000Z", 30),
      timed("2026-12-28T20:00:29.000Z"),
      timed("2026-12-28T20:00:30.000Z"),
      timed("2026-12-31T20:00:00.000Z"),
    ],
    ({ now, ...timer }) => {
      const seconds = timerElapsedSeconds({ userBookId: "x", ...timer }, Date.parse(now));
      return { seconds, minutes: timerMinutes(seconds) };
    },
  ),

  "timer-fill": ask("src/domain/reading-timer.ts", [null, 1, 45, 240, 241, 555, 1439, 1440], timerLogFill),
  "timer-words": ask("src/domain/reading-timer.ts", ["words"], () => TIMER_WORDS),

  "book-numbers": ask<NumbersQuestion, string | null>(
    "src/domain/book-page.ts",
    [
      ...[0, 950, 999, 1000, 12431, 12000, 99950, 999949, 999950, 1250000, 2000000].map((n) => ({ ask: "compact", n }) as const),
      { ask: "pages", page: null, before: 12 },
      { ask: "pages", page: 1, before: null },
      { ask: "pages", page: 34, before: 12 },
      { ask: "pages", page: 12, before: 12 },
      { ask: "pages", page: 10, before: 12 },
      { ask: "finished", started: "2026-12-01", finished: "2026-12-11", days: ["2026-12-01", "2026-12-01", "2026-12-04"], day: "2026-12-29" },
      { ask: "finished", started: "2026-12-01", finished: "2026-12-01", days: ["2026-12-01"], day: "2026-12-29" },
      { ask: "finished", started: "2026-12-05", finished: "2026-12-01", days: [], day: "2026-12-29" },
      { ask: "finished", started: null, finished: "2026-12-01", days: ["2026-11-01", "2026-12-01"], day: "2026-12-29" },
      { ask: "finished", started: "2001-01-01", finished: "2026-12-01", days: [], day: "2026-12-29" },
      { ask: "finished", started: "2025-12-20", finished: "2025-12-28", days: [], day: "2026-12-29" },
      { ask: "finished", started: "2025-12-20", finished: "2026-01-02", days: [], day: "2026-12-29" },
      { ask: "finished", started: "2026-12-01", finished: null, days: ["2026-12-01", "2026-12-02"], day: "2026-12-29" },
      ...[0, 25, 59, 60, 65, 1440].map((n) => ({ ask: "minutes", n }) as const),
      ...[0, 7, 247, 750, 3723, 36000].map((n) => ({ ask: "clock", n }) as const),
      ...[0, 59, 2700, 12000, 36300].map((n) => ({ ask: "words", n }) as const),
      ...[0, 59, 22320, 36300, 360000].map((n) => ({ ask: "hourMinute", n }) as const),
      ...["2026-12-17", "2026-01-05", "2026-13-05", "", "soon"].map((day) => ({ ask: "stamp", day }) as const),
      ...["finished", "reading", "want_to_read", "did_not_finish"].map((status) => ({ ask: "moved", status }) as const),
      ...[[0, 5], [2, 5], [5, 5], [1, 1], [0, 0]].map(([read, total]) => ({ ask: "collects", read, total }) as const),
    ],
    numbers,
  ),

  "headline-rating": ask(
    "src/domain/book-page.ts",
    [
      ratings(null, null, null),
      ratings([null, 0], [0, 0], null),
      ratings([4.5, 2], null, null),
      ratings([4.5, 2], [4.1, 12431], [4.4, 90]),
      ratings(null, [4.1, 12], [4.4, 90]),
      ratings(null, [4.1, 90], [4.4, 90]),
    ],
    headlineRating,
  ),

  "finish-estimate": ask(
    "src/domain/stats.ts",
    [estimate(null, null), estimate(0, "2026-12-28"), estimate(1, "2026-12-29"), estimate(4, "2027-01-01"), estimate(6, "2027-01-03"), estimate(7, "2027-01-04"), estimate(90, "2027-03-28")],
    (e) => describeFinish(e, "2026-12-28"),
  ),

  "finish-styles": ask("src/domain/finish-moment.ts", ["stamp", "confetti", "none", "fireworks", null], (style) => {
    const known = parseFinishMoment(style);
    return { style: known, ms: FINISH_MOMENT_MS[known], label: FINISH_MOMENT_LABELS[known], hint: FINISH_MOMENT_HINTS[known] };
  }),
  "finish-plays": ask(
    "src/domain/finish-moment.ts",
    [
      ...FINISH_MOMENTS.map((style) => finish(style, "reading", "finished", "2026-12-28")),
      finish("stamp", "reading", "finished", "2026-12-29"),
      finish("stamp", "reading", "finished", "2026-12-26"),
      finish("stamp", "want_to_read", "finished", null),
      finish("stamp", "finished", "finished", "2026-12-28"),
      finish("stamp", null, "finished", "2026-12-28"),
      finish("stamp", "reading", "did_not_finish", null),
      finish("confetti", "reading", "finished", "2026-12-28", true),
    ],
    (q) => playsFinishMoment({ ...q, style: parseFinishMoment(q.style) }),
  ),
  confetti: ask("src/domain/finish-moment.ts", [36, 3], (count) => confettiPieces(count)),

  // Dots as "#rrggbb", and the gray each becomes.
  "player-picture": ask(
    "src/domain/player-screenshot.ts",
    [
      ["#101418", "#1a2a3a", "#ffffff", "#8a94a0", "#205080"],
      ["#ffffff", "#f4f1ea", "#101010", "#777777", "#cc3300"],
      // On either side of the middle, and halves.
      ["#7f7f7f"],
      ["#808080"],
      ["#808080", "#7f7f7f", "#7d7e85", "#858585", "#010101", "#fefefe"],
      ["#333333", "#424242", "#4d4d4d", "#5c5c5c", "#666666"],
    ],
    (dots) => {
      const px = new Uint8ClampedArray(dots.flatMap((dot) => [1, 3, 5].map((i) => parseInt(dot.slice(i, i + 2), 16)).concat(255)));
      clearPicture(px);
      return dots.map((_, i) => px[i * 4]);
    },
  ),
  "player-rows": ask(
    "src/domain/player-screenshot.ts",
    [
      [],
      [{ text: "Chapter", x0: 0, x1: 70, height: 20 }, { text: "XVI", x0: 80, x1: 110, height: 20 }],
      [{ text: "leaves", x0: 0, x1: 70, height: 20 }, { text: "Chapter", x0: 111, x1: 180, height: 14 }, { text: "XVI", x0: 190, x1: 210, height: 14 }],
      [{ text: "leaves", x0: 0, x1: 70, height: 20 }, { text: "Chapter", x0: 110, x1: 180, height: 14 }],
    ],
    rowText,
  ),
  "player-text": ask(
    "src/domain/player-screenshot.ts",
    [
      player("both", "9:41", "Project Hail Mary", "Chapter 2", "14:03", "-1:02:41", "8h 3m left (1.5x)"),
      player("none", "9:41", "Project Hail Mary", "Chapter 2", "14:03", "-1:02:41", "8h 3m left (1.5x)"),
      player("numbered", "3:12", "50", "≡: Chapter 52", "Listen log", "02:06", "8h 7m left", "- 22:09", "1.0x"),
      player("numbered", "=: Chapter 52", "02:06\t8h 7m left\t- 22:0ął", "1.0×", "Speed"),
      player("numbered", "Chapter 52", "02:04 8h 7m left 22:10", "1,25×"),
      player("roman", "3:37", "This novel leaves\tChapter XVI", "II", "00:15\t6h 5s left\t—13:48", "0.4x"),
      player("both", "Opening Credits", "00:10", "2 hrs. 5 min. left"),
      player("none", "left", "Now playing", "12:75", "4×4 trucks"),
      player("none", ""),
    ],
    ({ chapters, text }) => ({ chapters: PLAYER_CHAPTERS[chapters as keyof typeof PLAYER_CHAPTERS], reading: readPlayerText(text, PLAYER_CHAPTERS[chapters as keyof typeof PLAYER_CHAPTERS]) }),
  ),

  "review-choices": ask("src/domain/reviews.ts", ["choices"], () => ({ moods: [...MOODS], most: MAX_MOODS, full: MOODS_FULL, paces: [...PACES] })),
  "genre-list": ask("src/domain/genres.ts", ["genres", "kinds"], (list) =>
    list === "genres" ? GENRES.map(({ slug, label }) => ({ slug, label })) : COMIC_KINDS.map((slug) => ({ slug, label: COMIC_KIND_LABEL[slug] })),
  ),
  "genre-of": ask(
    "src/domain/genres.ts",
    [
      { genre: null, book: { subjects: null, comic_kind: null } },
      { genre: "horror", book: { subjects: ["fantasy"], comic_kind: null } },
      { genre: "gone", book: { subjects: ["gone", "fantasy"], comic_kind: null } },
      { genre: null, book: { subjects: [], comic_kind: "manga" } },
      { genre: null, book: { subjects: ["horror"], comic_kind: "manga" } },
    ],
    genreOf,
  ),

  series: ask("src/domain/series-shelf.ts", SERIES, (source) => ({ copy: seriesOf(source), book: bookSeries(source) })),
  "series-by-title": ask("src/domain/series-shelf.ts", SHELVES, (books) => Object.fromEntries([...titleSeries(books)].map(([id, s]) => [id, { ...s, count: s.count ?? null }]))),
  "series-edit": ask<SeriesTyped, unknown>(
    "src/domain/series-shelf.ts",
    [
      typed(inCatalog, "Red Rising", "2"),
      typed(inCatalog, " Red  Rising ", "#2"),
      typed(inCatalog, "Red Rising", "3"),
      typed(inCatalog, "", ""),
      typed(inCatalog, "", "2"),
      typed(inCatalog, "Mine", ""),
      typed(inCatalog, "Mine", "2.5"),
      typed(inCatalog, "Mine", "2.555"),
      typed(inCatalog, "Mine", "0"),
      typed(inCatalog, "Mine", "ten"),
      typed(inCatalog, "Mine", "10000"),
      typed(inCatalog, "a".repeat(120), ""),
      typed(inCatalog, "a".repeat(121), ""),
      typed({ ...inCatalog, series_name: "Mine", series_position: 4 }, "Red Rising", "2"),
      typed({ ...inCatalog, series_name: "" }, "", ""),
      typed(copy({}, { title: "Mistborn #2" }), "Mistborn", "2"),
    ],
    ({ copy: source, name, position }) => seriesEdit(source, { name, position }),
  ),

  "word-filter": ask(
    "src/domain/moderation.ts",
    [
      ...BLOCKLIST.map((word) => ({ text: `you ${word}`, on: true })),
      ...[...ALSO_NAMES].map((word) => ({ text: `${word[0].toUpperCase()}${word.slice(1)} or ${word}`, on: true })),
      ...["Bullshit, all of it", "Scunthorpe, Hitchcock and a cockatoo", "Moby-Dick by Melville, then Philip K. Dick", "", "shit_shit shit2 éshit", "a shit.\nSHIT!"].map((text) => ({ text, on: true })),
      { text: "oh shit", on: false },
    ],
    ({ text, on }) => displayText(text, on),
  ),
  "review-waits": ask(
    "src/domain/reviews.ts",
    [
      { percent: "42%", name: "Mara", words: true, buddy: false },
      { percent: "42%", name: "Mara", words: false, buddy: false },
      { percent: "42%", name: "Mara", words: false, buddy: true },
    ],
    ({ percent, name, words, buddy }) => (buddy ? reviewWaitsText(name) : reviewShieldText(percent, name, words)),
  ),

  "series-line": ask(
    "src/domain/hardcover.ts",
    [
      { series_name: "Sherlock Holmes", series_position: 3, series_count: 9 },
      { series_name: "Discworld", series_position: 2.5, series_count: 41 },
      { series_name: "Discworld", series_position: 42, series_count: 41 },
      { series_name: "Red Rising", series_position: 2, series_count: null },
      { series_name: "Red Rising", series_position: 0, series_count: 6 },
      { series_name: "Red Rising", series_position: null, series_count: null },
      { series_name: "", series_position: 1, series_count: null },
      { series_name: null, series_position: null, series_count: null },
    ],
    describeSeries,
  ),

  recent: ask(
    "src/domain/bookcase.ts",
    [
      [
        active("never", null, "2026-12-28T10:00:00+00:00"),
        active("old", "2026-12-01T10:00:00.5+00:00", "2026-12-28T11:00:00+00:00"),
        active("new", "2026-12-27T10:00:00+00:00", "2026-12-02T10:00:00+00:00"),
        active("never-older", null, "2026-12-27T10:00:00+00:00"),
      ],
    ],
    (books) => byRecentActivity(books).map((b) => b.id),
  ),
};
