import { describe, expect, it } from "vitest";
import { parseAudibleCatalog, pickAudibleEdition, pickShortReading, type AudibleCandidate } from "./audible";

const ed = (
  asin: string,
  title: string,
  authors: string[],
  minutes: number,
  extra: Partial<AudibleCandidate> = {},
): AudibleCandidate => ({
  asin,
  title,
  authors,
  narrators: [],
  runtimeSeconds: minutes * 60,
  subtitle: null,
  language: "english",
  formatType: "unabridged",
  ...extra,
});

// What Audible's catalog answered on 2026-12-19 (checked from Connor's Mac).
const YUMI = [
  ed("B0D18CT2VY", "Yumi and the Nightmare Painter", ["Brandon Sanderson"], 883, { subtitle: "A Cosmere Novel" }),
  ed(
    "B0DJN1BCLS",
    "Yumi and the Nightmare Painter: A Cosmere Novel [Dramatized Adaptation]",
    ["Brandon Sanderson"],
    672,
  ),
  ed("B0F199XNPC", "Yumi and the Nightmare Painter", ["Brandon Sanderson", "Paula Telge — Translator"], 932, {
    language: "german",
  }),
];
const HAIL_MARY = [
  ed("B08G9PRS1K", "Project Hail Mary", ["Andy Weir"], 970),
  ed("8418037121", "Proyecto Hail Mary (castellano)", ["Andy Weir", "Javier Guerrero Gimeno"], 1103, {
    language: "spanish",
  }),
  ed("B0CTZVXP8H", "Project Hail Mary", ["Andy Weir"], 1025, { language: "italian" }),
  ed("B0B7ZK5B2D", "Summary and Review of Andy Weir's Project Hail Mary", ["Sybex Books"], 114),
  ed("B0D543GLT6", "Hail Mary", ["J.R. Rain"], 258),
];
const HOBBIT = [
  ed("B0099RKI5W", "The Hobbit", ["J.R.R. Tolkien"], 664),
  ed("1705009050", "The Hobbit", ["J. R. R. Tolkien"], 625),
  ed("B00FH73ZA8", "The Hobbit", ["J. R. R. Tolkien"], 147, {
    formatType: "abridged",
    subtitle: "The BBC TV soundtrack of the Jackanory multi-voice reading",
  }),
  ed("B002VA91WK", "The Hobbit (Dramatised)", ["J.R.R. Tolkien"], 222, {
    subtitle: "The Classic BBC Radio Production",
  }),
  ed("B002VA9IR8", "The Hobbit", ["J.R.R. Tolkien"], 253),
];

describe("pickAudibleEdition", () => {
  it("takes the full English reading, not the dramatized or translated one", () => {
    expect(
      pickAudibleEdition({ title: "Yumi and the Nightmare Painter", authors: ["Brandon Sanderson"] }, YUMI)?.asin,
    ).toBe("B0D18CT2VY");
  });

  it("ignores other languages, summaries and other books with a similar name", () => {
    expect(pickAudibleEdition({ title: "Project Hail Mary", authors: ["Andy Weir"] }, HAIL_MARY)?.asin).toBe(
      "B08G9PRS1K",
    );
  });

  it("takes the longest full reading when several match", () => {
    expect(
      pickAudibleEdition({ title: "The Hobbit, or There and Back Again", authors: ["J. R. R. Tolkien"] }, HOBBIT)?.asin,
    ).toBe("B0099RKI5W");
    expect(
      pickAudibleEdition({ title: "The Hobbit: Or There and Back Again", authors: ["J. R. R. Tolkien"] }, HOBBIT)?.asin,
    ).toBe("B0099RKI5W");
  });

  it("needs the same author", () => {
    expect(pickAudibleEdition({ title: "The Hobbit", authors: ["Somebody Else"] }, HOBBIT)).toBeNull();
  });

  it("is null when nothing is offered", () => {
    expect(
      pickAudibleEdition({ title: "Yumi and the Nightmare Painter", authors: ["Brandon Sanderson"] }, []),
    ).toBeNull();
  });
});

describe("pickShortReading", () => {
  // What Audible's catalog answered on 2026-12-29.
  const EGG = [ed("B00Q5NQ3DO", "The Egg", ["Andy Weir"], 8), ed("B0716H7M7K", "The Egg and Other Stories", ["Andy Weir"], 77)];
  const WILD = [
    ed("B002UZNBZE", "Where the Wild Things Are", ["Maurice Sendak"], 5),
    ed("B0CLGQ1NH9", "Where the Wild Things Are", ["Maurice Sendak"], 4, { subtitle: "A Caldecott Award Winner" }),
  ];

  it("takes a short story's own recording, which the chapter lookup turns down", () => {
    const egg = { title: "The Egg", authors: ["Andy Weir"], pages: null };
    expect(pickAudibleEdition(egg, EGG)).toBeNull();
    expect(pickShortReading(egg, EGG)?.asin).toBe("B00Q5NQ3DO");
  });

  it("takes the longest of a picture book's recordings", () => {
    expect(pickShortReading({ title: "Where the wild things are", authors: ["Maurice Sendak"], pages: 48 }, WILD)?.asin).toBe("B002UZNBZE");
  });

  it("isn't fooled by a few minutes of a longer book", () => {
    const sample = [ed("B000000001", "The Martian", ["Andy Weir"], 12)];
    expect(pickShortReading({ title: "The Martian", authors: ["Andy Weir"], pages: 369 }, sample)).toBeNull();
    const book = { title: "The Martian", authors: ["Andy Weir"], pages: null };
    expect(pickShortReading(book, [ed("B000000001", "The Martian", ["Andy Weir"], 12, { subtitle: "Free excerpt" })])).toBeNull();
    expect(pickShortReading(book, [ed("B000000001", "The Martian: Chapter One", ["Andy Weir"], 12)])).toBeNull();
  });

  it("needs the same author, and leaves full readings to the chapter lookup", () => {
    expect(pickShortReading({ title: "The Egg", authors: ["Somebody Else"], pages: null }, EGG)).toBeNull();
    expect(pickShortReading({ title: "The Hobbit", authors: ["J. R. R. Tolkien"], pages: null }, HOBBIT)).toBeNull();
  });
});

describe("parseAudibleCatalog", () => {
  it("keeps language, format and subtitle", () => {
    const [c] = parseAudibleCatalog({
      products: [
        {
          asin: "B0D18CT2VY",
          title: "Yumi",
          subtitle: "A Cosmere Novel",
          language: "English",
          format_type: "unabridged",
          runtime_length_min: 883,
        },
      ],
    });
    expect(c).toMatchObject({
      language: "english",
      formatType: "unabridged",
      subtitle: "A Cosmere Novel",
      runtimeSeconds: 52980,
    });
  });
});
