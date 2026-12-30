import { describe, expect, it } from "vitest";
import {
  audioFromPercent,
  chapterAt,
  chapterCount,
  chapterKey,
  chapterName,
  chapterNames,
  describeInMyFormat,
  mergeChapters,
  parseChapterLines,
  percentFromAudio,
  percentFromChapterTime,
  sameAudioEdition,
  type ChapterLists,
} from "./chapters";
import { audioPositionFromReading, readPlayerText, rowText } from "./player-screenshot";

describe("chapterKey", () => {
  it("gives the same key to the usual spellings of a numbered chapter", () => {
    for (const t of ["Chapter 12", "CHAPTER TWELVE", "12", "12. The Storm", "Chapter 12: The Storm", "Ch. 12", "Chapter XII", "Twelve"]) {
      expect(chapterKey(t)).toBe("ch:12");
    }
    expect(chapterKey("Chapter Twenty-One")).toBe("ch:21");
  });
  it("keeps named chapters as words", () => {
    expect(chapterKey("Prologue")).toBe("prologue");
    expect(chapterKey("Opening Credits")).toBe("opening credits");
    expect(chapterKey("Part One")).toBe("part one");
  });
});

// A 10-hour audiobook with 2 minutes of credits, and a text list with a prologue.
const lists: ChapterLists = {
  text: [
    { title: "Prologue", startPercent: 0 },
    { title: "Chapter 1", startPercent: 5 },
    { title: "Chapter 2", startPercent: 40 },
    { title: "Chapter 3", startPercent: 80 },
  ],
  audio: [
    { title: "Opening Credits", startSeconds: 0 },
    { title: "Prologue", startSeconds: 120 },
    { title: "Chapter 1", startSeconds: 2000 },
    { title: "Chapter 2", startSeconds: 14000 },
    { title: "Chapter 3", startSeconds: 30000 },
    { title: "End Credits", startSeconds: 35900 },
  ],
  audioSeconds: 36000,
};

describe("chapterNames", () => {
  it("says Chapter before a name that is only a number", () => {
    const names = { I: "Chapter I", "IV.": "Chapter IV", xii: "Chapter XII", "12": "Chapter 12", "01": "Chapter 1", "- 3 -": "Chapter 3", Six: "Chapter Six", "TWENTY-ONE": "Chapter Twenty-One", "\u200bTwo": "Chapter Two" };
    for (const [title, name] of Object.entries(names)) expect(chapterName(title)).toBe(name);
  });
  it("leaves every other name alone", () => {
    for (const title of ["Prologue", "Chapter 1", "1. The Storm", "1921", "Vi", "Liv", "MIX", "IIII", "10%", "9 3/4", "Part I", "Twenty One Pilots", "", "—"]) expect(chapterName(title)).toBe(title);
  });
  it("names the chapters of real books", () => {
    // Stoner, The Will of the Many, The Four Winds.
    expect(chapterNames(["Introduction", "Stoner", "I", "II", "III"])).toEqual(["Introduction", "Stoner", "Chapter I", "Chapter II", "Chapter III"]);
    expect(chapterNames(["Part I: Imperium Sine Fine", "I", "II", "Part II: Deus Nolens Exituus", "III"])[4]).toBe("Chapter III");
    expect(chapterNames(["Prologue", "1921", "One", "Two", "1934", "Three"])).toEqual(["Prologue", "1921", "Chapter One", "Chapter Two", "1934", "Chapter Three"]);
  });
  it("doesn't call a part or a section a chapter", () => {
    const same = [
      ["I", "Chapter 1", "Chapter 2", "II", "Chapter 3"], // The 5th Wave
      ["Chapter 1", "One", "Two", "Three", "Chapter 2", "One", "Two"], // Billy Summers
      ["Ten", "Emmett", "Duchess", "Nine", "Emmett", "Eight", "Woolly"], // The Lincoln Highway
      ["I", "1. The Storm", "2. The Calm", "II", "3. The Shore"],
      ["A", "B", "C", "I"],
    ];
    for (const titles of same) expect(chapterNames(titles)).toEqual(titles);
    expect(chapterNames(["I", "1", "2", "II", "3"])).toEqual(["I", "Chapter 1", "Chapter 2", "II", "Chapter 3"]);
  });
});

describe("mergeChapters", () => {
  it("lines a chapter called only I up with the audiobook's Chapter 1", () => {
    const stoner = mergeChapters({
      text: ["Introduction", "I", "II"].map((title, i) => ({ title, startPercent: i * 30 })),
      audio: ["Opening Credits", "Chapter 1", "Chapter 2"].map((title, i) => ({ title, startSeconds: i * 100 })),
      audioSeconds: 300,
    });
    expect(stoner.map((c) => [c.title, c.audioStart])).toEqual([["Introduction", null], ["Chapter I", 100], ["Chapter II", 200]]);
  });

  const chapters = mergeChapters(lists);
  it("uses the text list and attaches matching audio times", () => {
    expect(chapters.map((c) => c.title)).toEqual(["Prologue", "Chapter 1", "Chapter 2", "Chapter 3"]);
    expect(chapters[1]).toMatchObject({ startPercent: 5, endPercent: 40, audioStart: 2000, audioEnd: 14000 });
    expect(chapters[3]).toMatchObject({ endPercent: 100, audioStart: 30000, audioEnd: 35900 });
  });
  it("falls back to the audio list placed by time", () => {
    const audioOnly = mergeChapters({ ...lists, text: [] });
    expect(audioOnly).toHaveLength(6);
    expect(audioOnly[3].startPercent).toBeCloseTo(38.89, 1);
  });
  it("is empty with nothing to go on", () => {
    expect(mergeChapters({ text: [], audio: lists.audio, audioSeconds: null })).toEqual([]);
  });
});

describe("converting between formats", () => {
  const chapters = mergeChapters(lists);
  it("maps a listener halfway through chapter 2 to halfway through its text", () => {
    expect(percentFromAudio(chapters, 22000, 36000)).toBe(60);
  });
  it("uses a time ratio during credits", () => {
    expect(percentFromAudio(chapters, 60, 36000)).toBeCloseTo(0.17, 2);
  });
  it("goes back from a percent to audio time", () => {
    expect(audioFromPercent(chapters, 60, 36000)).toBe(22000);
    expect(audioFromPercent([], 50, 36000)).toBe(18000);
  });
  it("finds the chapter for a percent", () => {
    expect(chapterAt(chapters, 39.9)?.title).toBe("Chapter 1");
    expect(chapterAt(chapters, 40)?.title).toBe("Chapter 2");
  });
  it("logs from chapter plus time in or time left", () => {
    expect(percentFromChapterTime(chapters[2], { elapsed: 8000 })).toBe(60);
    expect(percentFromChapterTime(chapters[2], { left: 8000 })).toBe(60);
    // No audio times: a typed chapter length still works.
    const textOnly = mergeChapters({ ...lists, audio: [] });
    expect(percentFromChapterTime(textOnly[2], { elapsed: 30 * 60 }, 60 * 60)).toBe(60);
    expect(percentFromChapterTime(textOnly[2], { elapsed: 30 * 60 })).toBe(40);
  });
  it("only trusts chapter times for the same edition", () => {
    expect(sameAudioEdition(36000, 36500)).toBe(true);
    expect(sameAudioEdition(36000, 42000)).toBe(false);
    expect(sameAudioEdition(null, 36000)).toBe(false);
  });
});

describe("describeInMyFormat", () => {
  const chapters = mergeChapters(lists);
  const base = { chapters, viewerPercent: 50, viewerFormat: "physical" as const, viewerPages: 300, viewerSeconds: null };
  it("shows a page for paper readers", () => {
    expect(describeInMyFormat(45, base)).toBe("Ch. 2 · about p. 135 in yours");
  });
  it("hides chapter names ahead of the viewer", () => {
    expect(describeInMyFormat(90, { ...base, chapters: mergeChapters({ ...lists, text: [...lists.text.slice(0, 3), { title: "The Betrayal", startPercent: 80 }] }) })).toBe(
      "Ch. 4 of 4 · about p. 270 in yours",
    );
  });
  it("shows time left for listeners", () => {
    expect(describeInMyFormat(60, { ...base, viewerFormat: "audiobook", viewerSeconds: 36000 })).toBe("Ch. 2 · about 3h 53m left in yours");
  });
  it("says nothing at the very start or end", () => {
    expect(describeInMyFormat(0, base)).toBeNull();
    expect(describeInMyFormat(100, base)).toBeNull();
  });
});

describe("parseChapterLines", () => {
  it("reads audio start times", () => {
    expect(parseChapterLines("audio", "Opening Credits | 0:00\nChapter 1 | 0:02:00\nChapter 2 1:05:30")).toEqual({
      chapters: [
        { title: "Opening Credits", start: 0 },
        { title: "Chapter 1", start: 120 },
        { title: "Chapter 2", start: 3930 },
      ],
    });
  });
  it("reads text percents and pages, spreading unplaced chapters", () => {
    expect(parseChapterLines("text", "One\nTwo\nThree | p. 101\nFour", 200)).toEqual({
      chapters: [
        { title: "One", start: 0 },
        { title: "Two", start: 25 },
        { title: "Three", start: 50 },
        { title: "Four", start: 75 },
      ],
    });
    expect(parseChapterLines("text", "A | 0%\nB | 12.5%")).toEqual({ chapters: [{ title: "A", start: 0 }, { title: "B", start: 12.5 }] });
  });
  it("explains mistakes", () => {
    expect(parseChapterLines("audio", "Chapter 1 | 0:00\nChapter 2")).toHaveProperty("error");
    expect(parseChapterLines("text", "A | 50%\nB | 10%")).toHaveProperty("error");
    expect(parseChapterLines("text", "A | p. 4")).toHaveProperty("error");
  });
});

describe("readPlayerText", () => {
  const chapters = mergeChapters(lists);
  const screenshot = ["9:41", "Project Hail Mary", "Andy Weir", "Chapter 2", "14:03", "-1:02:41", "8h 3m left (1.5x)", "1.5x  Speed", "Sleep  Timer"].join("\n");

  it("reads chapter, times and speed", () => {
    expect(readPlayerText(screenshot, chapters)).toEqual({
      chapterTitle: "Chapter 2",
      chapterIndex: 2,
      chapterElapsed: 843,
      chapterLeft: 3761,
      bookLeft: 8 * 3600 + 3 * 60,
      speed: 1.5,
    });
  });
  it("prefers the book's time left, scaled for speed", () => {
    const reading = readPlayerText(screenshot, chapters);
    expect(audioPositionFromReading(reading, chapters, 72_000)).toBe(72_000 - Math.round((8 * 3600 + 3 * 60) * 1.5));
  });
  it("uses chapter plus time in when the book length isn't known", () => {
    const reading = readPlayerText(screenshot, chapters);
    expect(audioPositionFromReading(reading, chapters, null)).toBe(14000 + 843);
  });
  it("reads Audible's current player (status bar battery, icon before the chapter, spaced minus)", () => {
    const numbered = mergeChapters({
      text: Array.from({ length: 60 }, (_, i) => ({ title: String(i + 1), startPercent: (i * 100) / 60 })),
      audio: [],
      audioSeconds: null,
    });
    const text = ["3:12", "50", "WRITTEN BY MATT DINNIMAN", "≡: Chapter 52", "Clips & notes", "Title details", "Listen log", "02:06", "8h 7m left", "- 22:09", "1.0x", "Speed"].join("\n");
    expect(readPlayerText(text, numbered)).toMatchObject({
      chapterIndex: 51,
      chapterElapsed: 126,
      chapterLeft: 22 * 60 + 9,
      bookLeft: 8 * 3600 + 7 * 60,
      speed: 1,
    });
  });
  it("reads what the iPhone's OCR really returned for that screen (garbled last digit)", () => {
    const numbered = mergeChapters({
      text: Array.from({ length: 60 }, (_, i) => ({ title: String(i + 1), startPercent: (i * 100) / 60 })),
      audio: [],
      audioSeconds: null,
    });
    // One observation per line, same-row times in any order.
    const perBox = ["•••", "WRITTEN BY", "3:12", "MATT DINNIMAN", "50", "=: Chapter 52", "Clips & notes", "02:06", "- 22:0ął", "8h 7m left", "1.0×", "Speed"].join("\n");
    // Grouped into rows left to right.
    const byRow = ["••• WRITTEN BY 3:12", "MATT DINNIMAN 50", "=: Chapter 52", "Clips & notes Title details Listen log", "02:06 8h 7m left - 22:0ął", "1.0×", "Speed"].join("\n");
    for (const text of [perBox, byRow]) {
      expect(readPlayerText(text, numbered)).toMatchObject({
        chapterIndex: 51,
        chapterElapsed: 126,
        chapterLeft: 22 * 60 + 5,
        bookLeft: 8 * 3600 + 7 * 60,
        speed: 1,
      });
    }
    // Minus sign lost entirely: the row still gives elapsed first, left last.
    expect(readPlayerText("02:06 8h 7m left 22:09", numbered)).toMatchObject({ chapterElapsed: 126, chapterLeft: 1329 });
  });
  it("reads the Duo's three layouts as the iPhone's OCR returns them", () => {
    const numbered = mergeChapters({
      text: Array.from({ length: 60 }, (_, i) => ({ title: String(i + 1), startPercent: (i * 100) / 60 })),
      audio: [],
      audioSeconds: null,
    });
    const folded = "•••\nWRITTEN BY 3:12\nMATT DINNIMAN\nNARRATED BY 50\nJEFF HAYS\nMASOUERDAÇE BUTCHER'S DUNGEON CRAWLER CARL\n=: Chapter 52\nClips & notes Title details Listen log\n02:06 8h 7m left - 22:09\n30 30\n1.0×\nSpeed Car Mode Timer + Clip";
    const landscape = "3:37\nWRITTEN BY The Butcher's\nMATT DINNIMAN\nJEFF HAYS NARRATED BY Masquerade\nChapter 52\nMASQUERI BUTCHER'S DUNGEON CRAWLER CARL ONLY FROM audible Clips & notes Title details Listen log\n02:04 8h 7m left - 22:10\n30\n1.0×\nSpeed Car Mode Timer + Clip";
    const portrait = "3:38\nWRITTEN BY\nMATT DINNIN\nNARRATED BY\nJEFF HAYS\nMASQUERIZ BUTCHER'S DUNGEON CRAWLER CARL ONLY FROM audible\nChapter 52\nClips & notes Title details Listen log\n02:04 8h 7m left - 22:10\n30 30\n1.0×\nSpeed Car Mode Timer + Clip";
    expect(readPlayerText(folded, numbered)).toMatchObject({ chapterIndex: 51, chapterElapsed: 126, chapterLeft: 1329, bookLeft: 29220, speed: 1 });
    for (const text of [landscape, portrait]) {
      expect(readPlayerText(text, numbered)).toMatchObject({ chapterIndex: 51, chapterElapsed: 124, chapterLeft: 1330, bookLeft: 29220, speed: 1 });
    }
  });
  it("reads the wide layout with the cover beside the chapter and no minutes left", () => {
    const roman = mergeChapters({
      text: [],
      audio: [
        { title: "Chapter XV", startSeconds: 8329 },
        { title: "The Gaff", startSeconds: 8767 },
        { title: "Chapter XVI", startSeconds: 8770 },
        { title: "Chapter XVII", startSeconds: 9613 },
      ],
      audioSeconds: 30525,
    });
    // As the iPhone's OCR returned it, then as the website's did.
    const phone = '6:10\nAngel Down\t85\nDOWN\tPulitzer\tWENNER\n"This novel leaves\tPrize\tChapter XVI\nyou breathless."\n02:29\t6h 5s left\t- 11:34\nK\t30\t30\n1.0×\nSpeed\tCar Mode\tTimer\t+ Clip';
    const web = "@\ti.\t6:10\n85\nAngel Down\t(=)\ndy\tChapter XVI\n02:29\t6h 5s left\t- 11:34\n1.0x\t=\tOS)";
    for (const text of [phone, web]) {
      const r = readPlayerText(text, roman);
      expect(r).toEqual({ chapterTitle: "Chapter XVI", chapterIndex: 2, chapterElapsed: 149, chapterLeft: 694, bookLeft: 21605, speed: 1 });
      expect(audioPositionFromReading(r, roman, 30525)).toBe(8920);
      expect(readPlayerText(text).chapterTitle).toBe("Chapter XVI");
    }
    // A chapter that is only a name is found beside the cover too.
    expect(readPlayerText('"This novel leaves\tThe Gaff\n00:01\t6h 5s left\t- 00:02', roman).chapterIndex).toBe(1);
  });
  it("reads every way Audible writes the book's time left", () => {
    const left = (text: string) => readPlayerText(text).bookLeft;
    expect(left("6h 4m left")).toBe(21840);
    expect(left("6h 5s left")).toBe(21605);
    expect(left("6h left")).toBe(21600);
    expect(left("4m 5s left")).toBe(245);
    expect(left("45s left")).toBe(45);
    expect(left("nothing left")).toBeNull();
  });
  it("never takes a pause button or a skip number on a shared row for a chapter", () => {
    const bare = mergeChapters({ text: ["I", "II", "30"].map((title, i) => ({ title, startPercent: i * 30 })), audio: [], audioSeconds: null });
    expect(readPlayerText("K\t30\tII\t30", bare).chapterIndex).toBeNull();
    // A line of its own is the chapter, as Audible shows one called only "II".
    expect(readPlayerText("II\n02:29\t6h 5s left\t- 11:34", bare)).toMatchObject({ chapterIndex: 1, chapterTitle: "Chapter II" });
  });
  it("keeps words that stand apart on a row apart", () => {
    const word = (text: string, x0: number, x1: number) => ({ text, x0, x1, height: 20 });
    expect(rowText([word("dy", 10, 40), word("Chapter", 600, 700), word("XVI", 710, 750)])).toBe("dy\tChapter XVI");
    expect(rowText([])).toBe("");
  });
  it("copes with nothing useful", () => {
    const reading = readPlayerText("Library\nHome", chapters);
    expect(reading).toMatchObject({ chapterTitle: null, chapterIndex: null, bookLeft: null });
    expect(audioPositionFromReading(reading, chapters, 36000)).toBeNull();
  });
  it("picks up a chapter-looking line without a chapter list", () => {
    expect(readPlayerText("Chapter 7: Dust\n3:10\n-20:00\n2h left", []).chapterTitle).toBe("Chapter 7: Dust");
    expect(readPlayerText("Chapter 7: Dust\n3:10\n-20:00\n2h left", []).bookLeft).toBe(7200);
  });
});

describe("Audible metadata", async () => {
  const { asinFromInput, parseAudibleCatalog, parseAudnexusChapters } = await import("./audible");
  it("finds an ASIN in a pasted link", () => {
    expect(asinFromInput("https://www.audible.com/pd/Project-Hail-Mary-Audiobook/B08G9PRS1K?qid=1")).toBe("B08G9PRS1K");
    expect(asinFromInput("b08g9prs1k")).toBe("B08G9PRS1K");
    expect(asinFromInput("hello")).toBeNull();
  });
  it("parses catalog results", () => {
    expect(
      parseAudibleCatalog({
        products: [
          { asin: "B08G9PRS1K", title: "Project Hail Mary", authors: [{ asin: "x", name: "Andy Weir" }], narrators: [{ name: "Ray Porter" }], runtime_length_min: 970 },
          { asin: "bad", title: "Nope" },
        ],
      }),
    ).toEqual([
      {
        asin: "B08G9PRS1K",
        title: "Project Hail Mary",
        authors: ["Andy Weir"],
        narrators: ["Ray Porter"],
        runtimeSeconds: 58200,
        subtitle: null,
        language: null,
        formatType: null,
      },
    ]);
    expect(parseAudibleCatalog("garbage")).toEqual([]);
  });
  it("parses Audnexus chapters", () => {
    expect(
      parseAudnexusChapters({
        asin: "B08G9PRS1K",
        brandIntroDurationMs: 2043,
        runtimeLengthSec: 58200,
        chapters: [
          { lengthMs: 30000, startOffsetMs: 0, startOffsetSec: 0, title: "Opening Credits" },
          { lengthMs: 1000, startOffsetMs: 30000, startOffsetSec: 30, title: "Chapter 1" },
        ],
      }),
    ).toEqual({ asin: "B08G9PRS1K", runtimeSeconds: 58200, chapters: [{ title: "Opening Credits", start: 0 }, { title: "Chapter 1", start: 30 }] });
    expect(parseAudnexusChapters({ error: "not found" })).toBeNull();
  });
});

describe("long chapter lines", () => {
  it("are read as titles, quickly", () => {
    const started = Date.now();
    const line = "x" + " ".repeat(59_000) + "x";
    const result = parseChapterLines("audio", line);
    expect("chapters" in result && result.chapters[0].title).toHaveLength(200);
    expect(Date.now() - started).toBeLessThan(1000);
  });
});

describe("chapterCount", () => {
  it("counts Yumi's 41 numbered chapters, not its 77 audiobook entries", () => {
    const titles = [
      "Opening Credits", "Dedication", "Part 1", "Chapter 01", "Chapter 02", "Illustration Description", "Chapter 03",
      ...Array.from({ length: 20 }, (_, i) => `Chapter ${String(i + 4).padStart(2, "0")}`),
      "Part 2", "Illustration Description", "Chapter 24", "Illustration Description", "Chapter 24 continued",
      ...Array.from({ length: 17 }, (_, i) => `Chapter ${i + 25}`),
      "Chapter 41 continued", "Epilogue", "Another Epilogue", "Postscript", "Acknowledgments", "About the Author",
      "About the Narrators and Producer", "Closing Credits",
    ];
    expect(chapterCount(titles)).toBe(41);
  });

  it("counts named chapters when few are numbered", () => {
    expect(chapterCount(["Prologue", "The Boy Who Lived", "The Vanishing Glass", "Chapter 3", "Epilogue"])).toBe(5);
  });

  it("counts a book's parts when it has nothing else", () => {
    expect(chapterCount(["Opening Credits", "Part One", "Part Two", "Part Three", "End Credits"])).toBe(3);
  });

  it("keeps named parts that are headings out of a numbered list", () => {
    expect(chapterCount(["Book One: The Gathering", "1", "2", "3", "Book Two: The Storm", "4", "5"])).toBe(5);
  });

  it("keeps chapters that only start like a heading", () => {
    expect(chapterCount(["The Book of Shadows", "Book of Days", "Act of War"])).toBe(3);
  });

  it("counts the parts of a dramatization, not its preview", () => {
    const parts = Array.from({ length: 9 }, (_, i) => `Part ${i + 1}`);
    expect(chapterCount(["Opening Credits", ...parts, "End Credits", "Preview"])).toBe(9);
  });

  it("is null for an empty list", () => {
    expect(chapterCount([])).toBeNull();
  });
});
