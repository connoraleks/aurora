import { describe, expect, it } from "vitest";
import {
  coverIdFromUrl,
  coverOptions,
  editionTime,
  parseEditions,
  pickCover,
  pickEdition,
  publisherLine,
  isbn10to13,
  isCleanCover,
  isLibraryScan,
  isPortraitCover,
  isTinyCover,
  otherEditionCovers,
  rankEditions,
  sameEditionCovers,
  titleInLanguage,
  titleKey,
  titleToSave,
  localTitle,
  preferredLanguage,
  searchResultEdition,
  type Edition,
} from "./covers";

// Trimmed from openlibrary.org/works/…/editions.json for the Dungeon Crawler Carl books
// (December 2026), the series whose covers came out Spanish, German and large print.
const ed = (title: string, coverId: number, lang: string, publisher: string, date: string, format = ""): Edition => ({
  key: `OL${coverId}M`,
  title,
  coverId,
  languages: lang ? [lang] : [],
  publisher,
  publishDate: date,
  format: format || null,
  isbn13: null,
});

const feralGods = [
  ed("El portal de los dioses ferales", 15268853, "spa", "Nova", "2026"),
  ed("The Gate of the Feral Gods", 15258911, "eng", "Penguin Publishing Group", "03/11/2025", "Hardcover"),
  ed("The Gate of the Feral Gods", 15232581, "eng", "Dandy House", "2021-07-01", "eBook (Kindle)"),
  ed("Le Portail des dieux infernaux", 15224540, "", "Lorestone", "04/12/2025", "Broché"),
  ed("The Gate of the Feral Gods", 15133063, "eng", "Audible Studios", "2021-09-16", "Audible eAudiobook"),
  ed("The Gate of the Feral Gods", 11703128, "", "Independently published", "2021-06-14", "Paperback"),
];

const dcc = [
  ed("Dungeon Crawler Carl", 15258908, "", "Penguin Publishing Group", "08/27/2024", "Hardcover"),
  ed("Dungeon Crawler Carl", 15255497, "eng", "Ace", "2020", "Paperback"),
  ed("Dungeon Crawler Carl", 15224537, "", "Lorestone", "7/11/2024", "Broché"),
  ed("Dungeon Crawler Carl", 15184598, "ger", "TOR", "February 25, 2026", "Taschenbuch"),
  ed("Dungeon Crawler Carl", 15143022, "eng", "Random House Large Print", "2025-07-15", "Paperback"),
  ed("Dungeon Crawler Carl", 15132767, "eng", "Audible Studios", "2021-01-28", "Audible eAudiobook"),
  ed("Dungeon Crawler Carl", 15142916, "eng", "Dandy House", "2020-10-02", "eBook"),
];

const doomsday = [
  ed("Carl’s Doomsday Scenario", 15258909, "", "Penguin Publishing Group", "09/24/2024", "Hardcover"),
  ed("Carl e o Cenário Apocalíptico", 15237931, "por", "HarperCollins Brasil", "2025-11-24"),
  ed("Carl’s Doomsday Scenario", 15233678, "eng", "Dandy House", "2021-01-06", "eBook (Kindle)"),
  ed("Carl’s Doomsday Scenario", 11702962, "", "Independently published", "2021-01-06", "Paperback"),
];

describe("covers", () => {
  it("skips translations, audiobook tiles and the work's Spanish cover", () => {
    // Open Library's work cover for this book is the Spanish edition.
    expect(pickCover(feralGods, "The Gate of the Feral Gods", "eng", 15268853)).toBe(
      "https://covers.openlibrary.org/b/id/15232581-L.jpg",
    );
  });

  it("rejects a large-print work cover and prefers the original art", () => {
    expect(pickCover(dcc, "Dungeon Crawler Carl", "eng", 15143022)).toBe(
      "https://covers.openlibrary.org/b/id/15142916-L.jpg",
    );
  });

  it("keeps the work's own cover when it passes the checks", () => {
    expect(pickCover(doomsday, "Carl's Doomsday Scenario", "eng", 11702962)).toBe(
      "https://covers.openlibrary.org/b/id/11702962-L.jpg",
    );
  });

  it("picks the reader's language when they read in another one", () => {
    expect(pickCover(feralGods, "The Gate of the Feral Gods", "spa", 15268853)).toBe(
      "https://covers.openlibrary.org/b/id/15268853-L.jpg",
    );
    // Nothing in Japanese: fall back to English, not to a random translation.
    expect(pickCover(feralGods, "The Gate of the Feral Gods", "jpn", null)).toBe(
      "https://covers.openlibrary.org/b/id/15232581-L.jpg",
    );
    expect(pickCover([feralGods[0]], "The Gate of the Feral Gods", "eng", null)).toBeNull();
  });

  it("lists every edition to choose from, recommended first", () => {
    const options = coverOptions(feralGods, "The Gate of the Feral Gods", "eng", 15268853);
    expect(options).toHaveLength(6);
    expect(options[0]).toMatchObject({ recommended: true, label: "Dandy House · 2021 · eBook (Kindle)" });
    expect(options.filter((o) => o.recommended)).toHaveLength(1);
    // Other languages are still there, after the good ones.
    expect(options.at(-1)?.recommended).toBe(false);
  });

  it("parses editions.json", () => {
    const [first, ...rest] = parseEditions({
      entries: [
        {
          key: "/books/OL62599817M",
          title: "The Gate of the Feral Gods",
          covers: [-1, 15258911, 15258912],
          languages: [{ key: "/languages/eng" }],
          publishers: ["Penguin Publishing Group"],
          publish_date: "03/11/2025",
          physical_format: "Hardcover",
          isbn_13: ["978-0593955970"],
        },
        { key: "/books/OL1M", title: "No cover" },
      ],
    });
    expect(first).toEqual({
      key: "OL62599817M",
      title: "The Gate of the Feral Gods",
      coverId: 15258911,
      languages: ["eng"],
      publisher: "Penguin Publishing Group",
      publishDate: "03/11/2025",
      format: "Hardcover",
      isbn13: "9780593955970",
      otherCovers: [15258912],
    });
    expect(rest).toEqual([]);
    expect(parseEditions(null)).toEqual([]);
  });

  it("reads the reader's language and cover ids", () => {
    expect(preferredLanguage("es-MX,es;q=0.9,en;q=0.8")).toBe("spa");
    expect(preferredLanguage("xx, en-US")).toBe("eng");
    expect(preferredLanguage(null)).toBe("eng");
    expect(coverIdFromUrl("https://covers.openlibrary.org/b/id/123-L.jpg")).toBe(123);
    expect(coverIdFromUrl("https://evil.test/b/id/123-L.jpg")).toBeNull();
    expect(editionTime("2020")).toBeGreaterThan(editionTime("2020-10-02"));
    expect(editionTime(null)).toBe(Number.POSITIVE_INFINITY);
  });

  it("uses the best edition from search when it's in the reader's language", () => {
    const doc = {
      cover_i: 15268853,
      editions: { docs: [{ cover_i: 15258911, language: ["eng"], publisher: ["Penguin"], isbn: ["0593955978", "9780593955970"] }] },
    };
    expect(searchResultEdition(doc, "eng")).toEqual({ coverId: 15258911, isbn13: "9780593955970", title: null, subtitle: null });
    const audio = { cover_i: 1, editions: { docs: [{ cover_i: 2, language: ["eng"], publisher: ["Audible Studios"] }] } };
    expect(searchResultEdition(audio, "eng").coverId).toBe(1);
    expect(searchResultEdition({ cover_i: 5 }, "eng")).toEqual({ coverId: 5, isbn13: null, title: null, subtitle: null });
  });

  it("finds the English title of a translated work", () => {
    // Open Library files Roadside Picnic under its Russian title.
    const picnic = [
      ed("Пикник на обочине", 1, "rus", "Molodaya Gvardiya", "1972"),
      ed("Roadside Picnic", 2, "eng", "Macmillan", "1977", "Hardcover"),
      ed("Roadside Picnic", 3, "eng", "Chicago Review Press", "2012", "Paperback"),
      ed("Roadside Picnic & Tale of the Troika", 4, "eng", "Macmillan", "1977"),
      ed("Picknick am Wegesrand", 5, "ger", "Suhrkamp", "1981"),
    ];
    expect(titleInLanguage(picnic, "Пикник на обочине", "eng")).toBe("Roadside Picnic");
    expect(titleInLanguage(picnic, "Пикник на обочине", "rus")).toBeNull();
    expect(titleInLanguage(dcc, "Dungeon Crawler Carl", "eng")).toBeNull();
    expect(pickEdition(picnic, "Roadside Picnic", "eng", 1)?.coverId).toBe(2);
    expect(localTitle("Пикник на обочине", "Roadside Picnic")).toBe("Roadside Picnic");
    expect(localTitle("Piranesi", "PIRANESI")).toBe("Piranesi");
  });

  it("compares titles in any script", () => {
    expect(titleKey("Пикник на обочине")).toBe("пикник на обочине");
    expect(titleKey("Пикник на обочине")).not.toBe(titleKey("Солярис"));
    expect(titleKey("Café, Société!")).toBe("cafe societe");
    expect(titleKey("The 7½ Deaths")).toBe(titleKey("The 7 1/2 deaths"));
    // One English-labelled listing that kept the Russian title doesn't block the rename.
    const picnic = [
      ed("Пикник на обочине", 1, "rus", "Molodaya Gvardiya", "1972"),
      ed("Пикник на обочине", 6, "eng", "Unknown", "1980"),
      ed("Roadside Picnic", 2, "eng", "Macmillan", "1977"),
      ed("Roadside Picnic", 3, "eng", "Gollancz", "2007"),
    ];
    expect(titleInLanguage(picnic, "Пикник на обочине", "eng")).toBe("Roadside Picnic");
    // An unlabelled edition with an unrelated non-Latin title isn't taken for the same book.
    expect(pickEdition([ed("Солярис", 7, "", "Unknown", "1970")], "Пикник на обочине", "eng", null)).toBeNull();
  });

  it("shows the English edition's title in search results", () => {
    const doc = { title: "Пикник на обочине", cover_i: 1, editions: { docs: [{ title: "Roadside Picnic", cover_i: 2, language: ["eng"] }] } };
    expect(searchResultEdition(doc, "eng")).toMatchObject({ coverId: 2, title: "Roadside Picnic" });
  });

  // The Martian on Open Library (December 2026): the main work cover belongs to no edition,
  // and the earliest English-labelled edition was a Polish one ("Marsjanin").
  const martian = [
    ed("The Martian", 15206857, "eng", "Akurat", "2014", "Paperback"),
    ed("The Martian", 14641755, "eng", "Crown Publishers", "2014", "Hardcover"),
    ed("The Martian", 12065533, "eng", "Broadway Books", "2014", "Paperback"),
    ed("The Martian", 11446916, "eng", "Broadway Books", "2015", "Paperback"),
    ed("The Martian", 8069657, "eng", "Broadway Books", "2017", "Ebook"),
    ed("The Martian", 13832054, "", "Podium Publishing on Brilliance Audio", "Oct 28, 2014", "audio cd"),
  ];

  it("uses every cover the librarians set for the work, not only the first", () => {
    expect(pickEdition(martian, "The Martian", "eng", [11447888, 10860735, 8223196, 8217493, 8069657])?.coverId).toBe(8069657);
  });

  it("prefers the publisher that keeps reprinting the book over a one-off edition", () => {
    expect(pickEdition(martian, "The Martian", "eng", null)?.coverId).toBe(12065533);
    expect(publisherLine("Tor Fantasy")).toBe(publisherLine("TOR Books"));
    expect(publisherLine("The New American Library")).toBe(publisherLine("New American Library"));
    expect(publisherLine(null)).toBeNull();
  });

  it("never lets a lesser work cover beat the main one", () => {
    // Piranesi: the main cover is an unlabelled Bloomsbury edition; a later work cover is
    // an English-labelled reprint.
    const piranesi = [
      ed("Piranesi", 10226290, "", "Bloomsbury Publishing", "Sep 15, 2020", "hardcover"),
      ed("Piranesi", 13228480, "eng", "Amsterdam", "Sep 13, 2021", "paperback"),
    ];
    expect(pickEdition(piranesi, "Piranesi", "eng", [10226290, 13228480])?.coverId).toBe(10226290);
  });

  it("leads with the edition most readers shelved on Hardcover", () => {
    // Pride and Prejudice: Open Library's main cover is a plain cloth binding.
    const pp = [
      { ...ed("Pride and Prejudice", 14348537, "eng", "Nelson Doubleday", "1813", "hardcover"), readers: 0 },
      { ...ed("Pride and Prejudice", 2, "eng", "Penguin Classics", "2002", "Paperback"), readers: 4120 },
      { ...ed("Pride and Prejudice", 3, "eng", "Modern Library", "1995", "Paperback"), readers: 310 },
      // Popular, but an audiobook or a translation never wins.
      { ...ed("Pride and Prejudice", 4, "eng", "Audible Studios", "2015", "Audible"), readers: 9000 },
      { ...ed("Orgullo y prejuicio", 5, "spa", "Alba", "2010"), readers: 8000 },
    ];
    expect(pickEdition(pp, "Pride and Prejudice", "eng", [14348537])?.coverId).toBe(2);
    const options = coverOptions(pp, "Pride and Prejudice", "eng", [14348537]);
    expect(options[0]).toMatchObject({ recommended: true, label: "Penguin Classics · 2002 · Paperback · 4,120 readers on Hardcover" });
    // A couple of readers is noise: the librarians' main cover still leads.
    const few = pp.map((e) => ({ ...e, readers: e.coverId === 2 ? 2 : 0 }));
    expect(pickEdition(few, "Pride and Prejudice", "eng", [14348537])?.coverId).toBe(14348537);
  });

  it("shows today's printing of an ISBN that kept being reprinted", () => {
    // Dune (OL893414W): Ace's paperback has had one ISBN since 1990 and is on Open Library
    // three times. The 1990 picture came up beside today's covers of the other five books.
    const ace = (id: number, date: string | null, more: Partial<Edition> = {}) => ({
      ...ed("Dune", id, "eng", "Ace Books", date ?? "", "Paperback"),
      publishDate: date,
      isbn13: "9780441172719",
      readers: 9000,
      ...more,
    });
    const dune = [
      ace(15245289, "2010"),
      ace(284504, "September 1990"),
      ace(77, null),
      ace(15110282, "2020", { publisher: "Ace" }),
      ace(14565843, "August 2, 2005", { isbn13: "9780441013593", readers: 4000 }),
      ace(12375564, "1965", { publisher: "Chilton Books", isbn13: null, readers: 0 }),
    ];
    const order = (list: Edition[]) => rankEditions(list, "Dune", "eng", null).map((r) => r.e.coverId);
    expect(order(dune)).toEqual([15110282, 284504, 15245289, 77, 14565843, 12375564]);
    expect(order([...dune].reverse())).toEqual([15110282, 284504, 15245289, 77, 14565843, 12375564]);
    // Listed twice within a few years: the same book, so the first one stays.
    expect(order([ace(1, "1990"), ace(2, "1992")])).toEqual([1, 2]);
    // The cover the librarians set for the work still leads its ISBN.
    expect(pickEdition(dune, "Dune", "eng", [284504])?.coverId).toBe(284504);
    // Between different ISBNs nothing changes: the earliest is the original art, and an ISBN
    // counts from its first printing.
    const tied = dune.map((e) => ({ ...e, publisher: "Ace", readers: 0 }));
    expect(order(tied).slice(0, 2)).toEqual([12375564, 15110282]);
  });

  it("turns ISBN-10s into ISBN-13s", () => {
    expect(isbn10to13("0765350386")).toBe("9780765350381");
    expect(isbn10to13("076531178X")).toBe("9780765311788");
    expect(isbn10to13("123")).toBeNull();
  });

  it("tells a library's scanned copy from a clean picture", () => {
    const facts = (source: string | null, width = 522, height = 784) => ({ width, height, source });
    // The addresses Open Library notes for scans, old and new.
    expect(isLibraryScan(facts("https://archive.org/download/isbn_9780756404734/page/cover_w500_h500.jpg"))).toBe(true);
    expect(isLibraryScan(facts("http://www.archive.org/download/elantris00sand/page/elantris00sand_preview.jpg"))).toBe(true);
    expect(isLibraryScan(facts("https://ia800804.us.archive.org/BookReader/BookReaderPreview.php?id=slaughterhousefi00vonn"))).toBe(true);
    expect(isLibraryScan(facts("https://m.media-amazon.com/images/I/51x.jpg"))).toBe(false);
    expect(isLibraryScan(facts("https://notarchive.org/a.jpg"))).toBe(false);
    expect(isLibraryScan(facts("a picture of mine"))).toBe(false);
    expect(isLibraryScan(facts(null))).toBe(false);
    expect(isLibraryScan(null)).toBe(false);

    expect(isCleanCover(facts(null))).toBe(true);
    expect(isCleanCover(facts("https://archive.org/download/x/page/cover.jpg"))).toBe(false);
    // Small, square, or nothing known: the scan is the better cover.
    expect(isCleanCover(facts(null, 277, 419))).toBe(false);
    expect(isCleanCover(facts(null, 500, 500))).toBe(false);
    expect(isCleanCover(null)).toBe(false);
    // A phone's screenshot somebody added to Kafka on the Shore.
    expect(isCleanCover(facts(null, 720, 1608))).toBe(false);
    expect(isCleanCover(facts(null, 1080, 1920))).toBe(false);
  });

  it("renames a book under its original title, but never to drop an A or The", () => {
    expect(titleToSave("Пикник на обочине", "Пикник на обочине", "Roadside Picnic")).toBe("Roadside Picnic");
    expect(titleToSave("Roadside Picnic", "Пикник на обочине", "Roadside Picnic")).toBeNull();
    expect(titleToSave("A Short Stay in Hell", "A Short Stay in Hell", "Short Stay in Hell")).toBeNull();
    expect(titleToSave("Wager", "Wager", "The Wager")).toBe("The Wager");
    expect(titleToSave("Dune", "Dune", null)).toBeNull();
  });

  it("finds the other pictures of the same edition", () => {
    // The Wise Man's Fear (OL8479869W): DAW's hardcover is on Open Library three times.
    const isbn13 = "9780756404734";
    const daw = (id: number, more: Partial<Edition> = {}) => ({ ...ed("The Wise Man's Fear", id, "eng", "DAW Books", "2011"), isbn13, ...more });
    const editions = [
      daw(8294024, { otherCovers: [77] }),
      daw(12518396),
      daw(11480375, { otherCovers: [8294024, 78] }),
      daw(9, { isbn13: "9780756407124" }),
      daw(10, { publisher: "Brilliance Audio" }),
      daw(11, { languages: ["ger"] }),
    ];
    const ranked = rankEditions(editions, "The Wise Man's Fear", "eng", [8294024]);
    expect(ranked[0].e.coverId).toBe(8294024);
    expect(sameEditionCovers(ranked[0].e, ranked)).toEqual([12518396, 11480375, 77, 78]);
    // Without an ISBN only its own pictures are sure to be the same edition.
    expect(sameEditionCovers({ ...editions[0], isbn13: null }, ranked)).toEqual([77]);
  });

  it("looks for a bigger copy among the book's other editions, never a translation or an audiobook", () => {
    // Golden Son (OL19340986W): the ebook leads, and its picture is tiny.
    const son = (id: number, isbn13: string, more: Partial<Edition> = {}) => ({ ...ed("Golden Son", id, "eng", "Del Rey", "2015"), isbn13, ...more });
    const editions = [
      son(15351550, "9780345539823", { readers: 5000 }),
      son(14624865, "9780345539816", { otherCovers: [9321483] }),
      son(77, "9780345539823"),
      son(13963041, "9788364030680", { languages: ["pol"] }),
      son(12047888, "9781664411418", { publisher: "Recorded Books" }),
    ];
    const ranked = rankEditions(editions, "Golden Son", "eng", null);
    expect(ranked[0].e.coverId).toBe(15351550);
    // 77 shares its ISBN: that one is the same edition's other picture.
    expect(otherEditionCovers(ranked[0].e, ranked)).toEqual([14624865, 9321483]);

    expect(isTinyCover({ width: 266, height: 400, source: null })).toBe(true);
    expect(isTinyCover({ width: 330, height: 500, source: null })).toBe(false);
    // Unknown sizes are left alone.
    expect(isTinyCover({ width: 0, height: 0, source: null })).toBe(false);
    expect(isTinyCover(null)).toBe(false);
  });

  it("lists the cover the app picked first, also when it's an edition's second picture", () => {
    const picked = { ...feralGods[0], coverId: 999 };
    const options = coverOptions(feralGods, "The Gate of the Feral Gods", "eng", null, picked);
    expect(options).toHaveLength(7);
    expect(options[0]).toMatchObject({ coverUrl: "https://covers.openlibrary.org/b/id/999-L.jpg", recommended: true });
    expect(options.filter((o) => o.recommended)).toHaveLength(1);
    // One that is on the list already moves up, and isn't there twice.
    expect(coverOptions(feralGods, "The Gate of the Feral Gods", "eng", null, feralGods[1])).toHaveLength(6);
  });

  it("treats wraparound and square images as not book-shaped", () => {
    expect(isPortraitCover({ width: 323, height: 500 })).toBe(true);
    // The Maze Runner's wraparound scan on Open Library.
    expect(isPortraitCover({ width: 500, height: 402 })).toBe(false);
    expect(isPortraitCover({ width: 500, height: 500 })).toBe(false);
    expect(isPortraitCover(null)).toBe(true);
  });
});
