import { describe, expect, it } from "vitest";
import { audibleSearches, parseAudibleCatalog, pickAudibleEdition, pickShortReading, type AudibleCandidate } from "./audible";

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

  // Audible's Dark Tower listing on 2027-01-02: each book twice, under the series' name and number.
  const KING = ["Stephen King"];
  const DARK_TOWER = [
    ed("B019NNU7XE", "Dark Tower I", KING, 440, { subtitle: "The Gunslinger" }),
    ed("B008ALC7JS", "The Dark Tower I: The Gunslinger", KING, 439, { subtitle: "(Volume 1)" }),
    ed("B000000002", "Dark Tower II", KING, 765, { subtitle: "The Drawing of the Three" }),
    ed("B000000003", "The Dark Tower II: The Drawing Of The Three", KING, 766, { subtitle: "(Volume 2)" }),
  ];

  it("finds a book listed under its series and number, in the subtitle or after the colon", () => {
    const gunslinger = { title: "The Gunslinger", authors: KING };
    expect(pickAudibleEdition(gunslinger, DARK_TOWER)?.asin).toBe("B019NNU7XE");
    expect(pickAudibleEdition(gunslinger, [DARK_TOWER[1]])?.asin).toBe("B008ALC7JS");
    expect(pickAudibleEdition({ title: "The Drawing of the Three", authors: KING }, DARK_TOWER)?.asin).toBe("B000000003");
  });

  it("still needs the same author for a book listed under its series", () => {
    expect(pickAudibleEdition({ title: "The Gunslinger", authors: ["Somebody Else"] }, DARK_TOWER)).toBeNull();
  });

  it("doesn't take another book of the series for the one the series is named after", () => {
    const keyhole = ed("B000000004", "The Wind Through the Keyhole", KING, 630, { subtitle: "The Dark Tower" });
    expect(pickAudibleEdition({ title: "The Dark Tower", authors: KING }, [keyhole])).toBeNull();
  });

  it("prefers the book's own title to a longer listing under a series", () => {
    const own = ed("B000000005", "The Gunslinger", KING, 400);
    expect(pickAudibleEdition({ title: "The Gunslinger", authors: KING }, [...DARK_TOWER, own])?.asin).toBe("B000000005");
  });

  // What Audible's catalog answered on 2027-01-02, for books the lookup had missed.
  const one = (title: string, author: string, candidate: AudibleCandidate) =>
    pickAudibleEdition({ title, authors: [author] }, [candidate])?.asin ?? null;

  it("finds a book after its series' name when that has no number", () => {
    expect(one("Assassin's Apprentice", "Robin Hobb", ed("B003AO3P5A", "The Farseer: Assassin's Apprentice", ["Robin Hobb"], 1038))).toBe("B003AO3P5A");
  });

  it("knows an author written the other way around, or with a degree", () => {
    const threeBody = ed("B0CTRZ4XGN", "The Three-Body Problem", ["Cixin Liu", "Ken Liu - translator"], 833);
    expect(one("The Three-Body Problem", "Liu Cixin", threeBody)).toBe("B0CTRZ4XGN");
    const hallows = ed("B0D1CWTPYD", "Harry Potter and the Deathly Hallows (Narrated by Stephen Fry)", ["J.K. Rowling"], 1439);
    expect(one("Harry Potter and the Deathly Hallows", "Rowling, J.K.", hallows)).toBe("B0D1CWTPYD");
    expect(one("Dopamine Nation", "Anna Lembke", ed("0593409221", "Dopamine Nation", ["Anna Lembke MD"], 371))).toBe("0593409221");
    expect(one("The In-Between", "Hadley Vlahos", ed("B00000000B", "The In-Between", ["Hadley Vlahos R.N."], 439))).toBe("B00000000B");
    expect(one("Protocols", "Andrew D. Huberman", ed("B00000000C", "Protocols", ["Andrew D. Huberman Ph.D."], 1085))).toBe("B00000000C");
    expect(one("Cat's Cradle", "Kurt Vonnegut,Jr.", ed("B000000006", "Cat's Cradle", ["Kurt Vonnegut"], 430))).toBe("B000000006");
  });

  it("doesn't take a shared first name for the same author", () => {
    expect(one("The Visitor", "Henry James", ed("B000000007", "The Visitor", ["James Patterson"], 500))).toBeNull();
  });

  it("looks past editions, dashes, and British spelling", () => {
    expect(one("Investing For Dummies", "Eric Tyson", ed("B00000000D", "Investing for Dummies, 9th Edition", ["Eric Tyson MBA"], 1134))).toBe("B00000000D");
    expect(one("Debt: The First 5,000 Years", "David Graeber", ed("B00000000E", "Debt - Updated and Expanded", ["David Graeber"], 1068))).toBe("B00000000E");
    expect(one("The Color of Magic", "Terry Pratchett", ed("B00000000F", "The Colour of Magic", ["Terry Pratchett"], 478))).toBe("B00000000F");
    expect(one("Money Master the Game: 7 Simple Steps", "Anthony Robbins", ed("B00000000G", "Money: Master the Game", ["Tony Robbins"], 1263))).toBe("B00000000G");
  });

  it("prefers the plain title to a later book that only adds a number", () => {
    const monsters = [
      ed("B00000000H", "He Who Fights with Monsters", ["Shirtaloon"], 1700),
      ed("B00000000J", "He Who Fights with Monsters, Book 3", ["Shirtaloon"], 1900),
    ];
    expect(pickAudibleEdition({ title: "He Who Fights with Monsters", authors: ["Shirtaloon"] }, monsters)?.asin).toBe("B00000000H");
  });

  it("keeps young readers' editions and translations apart from the original", () => {
    const figures = ed("B01I28NTJU", "Hidden Figures", ["Margot Lee Shetterly"], 647);
    expect(one("Hidden Figures: Young Readers' Edition", "Margot Lee Shetterly", figures)).toBeNull();
    expect(one("Hidden Figures", "Margot Lee Shetterly", { ...figures, subtitle: "Young Readers' Edition" })).toBeNull();
    expect(one("The Dixon rule - Version française", "Elle Kennedy", ed("B00000000K", "The Dixon Rule", ["Elle Kennedy"], 700))).toBeNull();
  });

  it("looks past the book's number, a subtitle after a full stop, and spaces", () => {
    const hallows = ed("B017WJ5ZK6", "Harry Potter and the Deathly Hallows, Book 7", ["J.K. Rowling"], 1296);
    expect(one("Harry Potter and the Deathly Hallows", "J.K. Rowling", hallows)).toBe("B017WJ5ZK6");
    expect(one("All About Love. New Visions", "bell hooks", ed("B000000008", "All About Love", ["bell hooks"], 400))).toBe("B000000008");
    expect(one("Weave World", "Clive Barker", ed("B000000009", "Weaveworld", ["Clive Barker"], 1300))).toBe("B000000009");
    expect(one("Mr. Mercedes", "Stephen King", ed("B00000000A", "Mr. Nobody", ["Stephen King"], 800))).toBeNull();
  });

  it("is null when nothing is offered", () => {
    expect(
      pickAudibleEdition({ title: "Yumi and the Nightmare Painter", authors: ["Brandon Sanderson"] }, []),
    ).toBeNull();
  });
});

describe("audibleSearches", () => {
  it("asks for title and author, then the bare title with the surname, then the bare title", () => {
    // Audible finds nothing for "Boy's life Robert R. McCammon": it lists Robert McCammon.
    expect(audibleSearches({ title: "Boy's life", authors: ["Robert R. McCammon"] })).toEqual([
      "Boy's life Robert R. McCammon",
      "Boy's life McCammon",
      "Boy's life",
    ]);
    expect(audibleSearches({ title: "Cat's Cradle: A Novel", authors: ["Kurt Vonnegut,Jr."] })).toEqual([
      "Cat's Cradle: A Novel Kurt Vonnegut,Jr.",
      "Cat's Cradle Vonnegut",
      "Cat's Cradle",
    ]);
  });

  it("never asks the same thing twice", () => {
    expect(audibleSearches({ title: "Beowulf", authors: [] })).toEqual(["Beowulf"]);
    expect(audibleSearches({ title: "Republic", authors: ["Plato"] })).toEqual(["Republic Plato", "Republic"]);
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
