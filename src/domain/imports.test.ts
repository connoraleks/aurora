import { describe, expect, it } from "vitest";
import { parseCsv } from "./csv";
import {
  applyOptions,
  cleanReview,
  detectSource,
  exportDate,
  formatFromBinding,
  ImportFileError,
  parseExport,
  pickMatch,
  splitAuthors,
  splitSeries,
  stripSampleLabel,
  summarize,
  titleSimilarity,
  toImportPayload,
} from "./imports";
import type { BookCandidate } from "./book-search";

const HEADER =
  "Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies";

const GOODREADS = [
  HEADER,
  `8855321,"Leviathan Wakes (The Expanse, #1)",James S.A. Corey,"Corey, James S.A.","",="0316129089",="9780316129084",5,4.27,Orbit,Paperback,561,2011,2011,2021/03/14,2020/12/01,"sci-fi, favourites","sci-fi (#3), favourites (#1)",read,"Loved it.<br/><br/>Holden &amp; crew!",true,my secret note,2,1`,
  `13497818,The Fifth Season,N.K. Jemisin,"Jemisin, N.K.","",="",="",0,4.3,Orbit,Kindle Edition,468,2015,2015,,2023/01/02,"currently-reading",,currently-reading,,,,0,0`,
  `1,"Piranesi",Susanna Clarke,"Clarke, Susanna","",="",="",0,4.2,Bloomsbury,Hardcover,272,2020,2020,,2023/02/02,"to-read",,to-read,,,,0,0`,
  `2,"Gave Up On This",Some Author,"Author, Some","",="",="",2,3.1,X,Audible Audio,,2019,,,2023/02/02,"dnf",,dnf,,,,0,0`,
  `3,"Owned Unread",Another Writer,"Writer, Another","",="",="",0,3.1,X,ebook,100,2019,,,2023/02/02,"owned-unread",,owned-unread,,,,0,0`,
  `,,,,,,,,,,,,,,,,,,,,,,,`,
].join("\r\n");

describe("CSV", () => {
  it("handles quotes, doubled quotes, commas and line breaks inside fields", () => {
    expect(parseCsv('a,b\n"x, y","he said ""hi""\nthen left"\n')).toEqual([
      ["a", "b"],
      ["x, y", 'he said "hi"\nthen left'],
    ]);
  });

  it("drops a byte-order mark and blank lines", () => {
    expect(parseCsv("﻿a,b\r\n\r\n1,2")).toEqual([
      ["a", "b"],
      ["1", "2"],
    ]);
  });
});

describe("Goodreads export", () => {
  const parsed = parseExport(GOODREADS);
  const [expanse, fifth, piranesi, dnf, owned] = parsed.rows;

  it("is recognised and every real row is kept", () => {
    expect(parsed.source).toBe("goodreads");
    expect(parsed.rows).toHaveLength(5);
    expect(parsed.skipped).toBe(1);
  });

  it("maps a read book with series, rating, date, format, review and shelves", () => {
    expect(expanse).toMatchObject({
      sourceId: "8855321",
      title: "Leviathan Wakes",
      seriesName: "The Expanse",
      seriesPosition: 1,
      authors: ["James S.A. Corey"],
      isbn13: "9780316129084",
      status: "finished",
      rating: 10,
      finishedOn: "2021-03-14",
      readCount: 2,
      format: null,
      pageCount: 561,
      publishedYear: 2011,
      review: "Loved it.\n\nHolden & crew!",
      reviewHasSpoilers: true,
      shelves: ["sci-fi", "favourites"],
    });
  });

  it("maps currently reading, to-read, DNF and a custom exclusive shelf", () => {
    expect(fifth).toMatchObject({ status: "reading", isbn13: null, rating: null, format: "ebook", finishedOn: null, readCount: null, shelves: [] });
    expect(piranesi).toMatchObject({ status: "want_to_read", format: null });
    expect(dnf).toMatchObject({ status: "did_not_finish", rating: 4, format: "audiobook", shelves: [] });
    expect(owned).toMatchObject({ status: "want_to_read", shelves: ["owned-unread"] });
  });

  it("never carries private notes", () => {
    expect(JSON.stringify(parsed.rows)).not.toContain("secret");
  });

  it("summarises and applies the reader's choices", () => {
    expect(summarize(parsed.rows)).toMatchObject({ total: 5, finished: 1, reading: 1, wantToRead: 2, didNotFinish: 1, reviews: 1, shelves: 3 });
    const chosen = applyOptions(parsed.rows, { wantToRead: false, reviews: false });
    expect(chosen).toHaveLength(3);
    expect(chosen[0].review).toBeNull();
    expect(chosen[0].reviewHasSpoilers).toBe(false);
  });

  it("rejects files that aren't exports, and tells the three sites apart by their headers", () => {
    expect(() => parseExport("Title,Author\nX,Y")).toThrow(ImportFileError);
    expect(() => parseExport("Title,Author,Status\nX,Y,Read")).toThrow(/Goodreads, StoryGraph, Hardcover or Audible/);
    expect(detectSource(["Title", "Authors", "ISBN/UID", "Read Status", "Star Rating"])).toBe("storygraph");
    expect(detectSource(HARDCOVER_HEADER.split(","))).toBe("hardcover");
    expect(detectSource(HARDCOVER_HEADER.toUpperCase().split(","))).toBe("hardcover");
    expect(detectSource(HEADER.split(","))).toBe("goodreads");
  });
});

// The 37 columns of Hardcover's library export (also its "custom import" format).
const HARDCOVER_HEADER =
  "Title,Author,Series,Status,Privacy,Hardcover Book ID,Hardcover Edition ID,ISBN 10,ISBN 13,ASIN,Media,Country Code,Language Code,Binding,Pages,Duration in Seconds,Publish Date,Publisher,Genres,Moods,Tags,Content Warnings,Lists,Date Added,Date Started,Date Finished,Rating,Review,Review Contains Spoilers,Sponsored Review,Review Date,Review URL,Review Media URL,Private Notes,Owned,Compilation,Review Slate";

const HARDCOVER = [
  HARDCOVER_HEADER,
  // Read twice, half-star rating, a review with a line break, lists with positions, owned.
  `Leviathan Wakes,"James S.A. Corey, Jefferson Mays (Narrator)",The Expanse (#1.0),Read,Public,427578,30400001,0316129089,9780316129084,,Book,us,en,Paperback,561,,2011-06-15,Orbit,"Science Fiction, Space",Tense,,,"Favourites (#2), Book club",2020-12-01,"2019-01-05,2021-03-01","2019-02-01,2021-03-14",4.5,"Loved it.\nHolden & crew!",true,false,2021-03-15T08:12:44Z,,,my secret note,true,No,{}`,
  `The Fifth Season,N.K. Jemisin,The Broken Earth (#1.0),Currently Reading,Public,300,,,,,Ebook,us,en,,468,,2015,,,,,,,2023-01-02,2023-01-05,,,,false,false,,,,,false,No,{}`,
  `Project Hail Mary,Andy Weir,,Read,Public,301,,,,B08FHBV4ZX,Audio,us,en,,,58264,2021-05-04,,,,,,,2022-01-10,2022-01-01,2022-01-23,5,,false,false,,,,,false,No,{}`,
  `Piranesi,Susanna Clarke,,Want to Read,Public,302,,,,,Book,us,,,,,,,,,,,Wishlist (#1),2023-02-02,,,,,false,false,,,,,false,No,{}`,
  `Gave Up On This,Some Author,,Did Not Finish,Public,303,,,,,Book,us,,,610,,,,,,,,,2024-04-20,2024-05-01,,2,Not for me.,false,false,,,,,false,No,{}`,
  `Set Aside,Ola Strand,,Paused,Public,304,,,,,,us,,,,,,,,,,,,2025-02-20,2025-03-01,,,,false,false,,,,,false,No,{}`,
  // In a list but on no shelf, a row without a title, and a spreadsheet-mangled ISBN with a bad rating.
  `Only Listed,Ola Strand,,None,Public,305,,,,,,us,,,,,,,,,,,Favourites,,,,,,false,false,,,,,false,No,{}`,
  `,Nobody,,Read,Public,306,,,,,,us,,,,,,,,,,,,,,,,,false,false,,,,,false,No,{}`,
  `Numbers Lost,Ana Weiss,,Read,Public,307,,,9.78E+12,,,us,,,,,,,,,,,,,,,7,,false,false,,,,,false,No,{}`,
].join("\n");

describe("Hardcover export", () => {
  const parsed = parseExport(HARDCOVER);
  const [expanse, fifth, hailMary, piranesi, dnf, paused, numbers] = parsed.rows;

  it("reads statuses, skipping books on no shelf and rows without a title", () => {
    expect(parsed.source).toBe("hardcover");
    expect(parsed.rows).toHaveLength(7);
    expect(parsed.skipped).toBe(2);
    expect(parsed.rows.map((r) => r.status)).toEqual(["finished", "reading", "finished", "want_to_read", "did_not_finish", "reading", "finished"]);
  });

  it("maps a finished book: latest read, start of that read, read count, half stars, review, lists", () => {
    expect(expanse).toEqual({
      sourceId: "427578",
      title: "Leviathan Wakes",
      authors: ["James S.A. Corey"], // the narrator is dropped
      isbn13: "9780316129084",
      pageCount: 561,
      publishedYear: 2011,
      seriesName: "The Expanse",
      seriesPosition: 1,
      status: "finished",
      rating: 9,
      startedOn: "2021-03-01",
      finishedOn: "2021-03-14",
      readCount: 2,
      format: null,
      review: "Loved it.\nHolden & crew!",
      reviewHasSpoilers: true,
      shelves: ["Favourites", "Book club", "Owned"],
    });
  });

  it("maps formats, dates and loose values", () => {
    expect(fifth).toMatchObject({ format: "ebook", startedOn: "2023-01-05", finishedOn: null, publishedYear: 2015, pageCount: 468, readCount: null });
    expect(hailMary).toMatchObject({ format: "audiobook", rating: 10, startedOn: "2022-01-01", finishedOn: "2022-01-23", isbn13: null, readCount: 1 });
    expect(piranesi).toMatchObject({ shelves: ["Wishlist"], format: null, rating: null });
    expect(dnf).toMatchObject({ rating: 4, review: "Not for me.", finishedOn: null, startedOn: "2024-05-01" });
    expect(paused).toMatchObject({ format: null, startedOn: "2025-03-01" });
    // "9.78E+12" is no ISBN and 7 stars is no rating; a read with no date still counts once.
    expect(numbers).toMatchObject({ isbn13: null, rating: null, finishedOn: null, readCount: 1 });
  });

  it("reads a real export's quirks: a repeated start date, an empty pair of finish dates, empty lists", () => {
    // The shape of a row from a real hardcover.app export (December 2026).
    const real = parseExport(
      [
        HARDCOVER_HEADER,
        `The Adventures of Sherlock Holmes,Arthur Conan Doyle,Sherlock Holmes (#3.0),Currently Reading,Public,430448,31194201,1542015685,9781542015684,,Ebook,us,en,,224,,2019-04-23,,,,,,"",2026-12-08,"2026-12-08,2026-12-08",",",,,false,false,,,,,false,No,{}`,
      ].join("\n") + "\n",
    );
    expect(real.rows).toEqual([
      {
        sourceId: "430448",
        title: "The Adventures of Sherlock Holmes",
        authors: ["Arthur Conan Doyle"],
        isbn13: "9781542015684",
        pageCount: 224,
        publishedYear: 2019,
        seriesName: "Sherlock Holmes",
        seriesPosition: 3,
        status: "reading",
        rating: null,
        startedOn: "2026-12-08",
        finishedOn: null,
        readCount: null,
        format: "ebook",
        review: null,
        reviewHasSpoilers: false,
        shelves: [],
      },
    ]);
  });

  it("sends the Hardcover id, not a Goodreads id", () => {
    const payload = toImportPayload(expanse, { kind: "isbn", candidate: null }, "hardcover");
    expect(payload).toMatchObject({ hardcover_id: "427578", goodreads_id: null, external_id: "427578", moods: [], pace: null });
  });

  it("reads Hardcover's own custom-import files too: any case, spaced dates, Yes for owned", () => {
    const custom = parseExport(
      [
        HARDCOVER_HEADER,
        `Small Gods,Terry Pratchett,,read,,,,,,,,,,,,,,,,,,,"Recommendations, Discworld (#13)",2015-01-15,"2015-01-15, 2022-06-10","2015-01-22, 2022-06-19",5,This book is **amazing**.\\n\\nAnother paragraph.,,,,,,,Yes,,`,
        `Quiet Rooms,Lea Marchetti,,WANT TO READ,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,No,,`,
      ].join("\n"),
    );
    expect(custom.rows[0]).toMatchObject({
      sourceId: null,
      status: "finished",
      startedOn: "2022-06-10",
      finishedOn: "2022-06-19",
      readCount: 2,
      review: "This book is **amazing**.\n\nAnother paragraph.",
      shelves: ["Recommendations", "Discworld", "Owned"],
    });
    expect(custom.rows[1]).toMatchObject({ status: "want_to_read", shelves: [] });
  });
});

const STORYGRAPH = [
  "Title,Authors,Contributors,ISBN/UID,Format,Read Status,Date Added,Last Date Read,Dates Read,Read Count,Moods,Pace,Character- or Plot-Driven?,Strong Character Development?,Loveable Characters?,Diverse Characters?,Flawed Characters?,Star Rating,Review,Content Warnings,Content Warning Description,Tags,Owned?",
  `Piranesi,Susanna Clarke,,9780316129084,hardcover,read,2021/01/05,2021/01/20,"2020/03/01-2020/03/09, 2021/01/10-2021/01/20",2,"mysterious, reflective, whimsical",slow,Character,Yes,Yes,No,Yes,4.25,<div>So strange.<br><br>So good.</div>,,,"favorites, book-club",Yes`,
  `"Leviathan Wakes (The Expanse, #1)","James S.A. Corey, Ty Franck",,B07XYZ1234,audio,currently-reading,2024/02/01,,2024/02/03,0,,,,,,,,,,,,,No`,
  `The Fifth Season,N.K. Jemisin,,,digital,to-read,2024/02/01,,,0,,,,,,,,,,,,,No`,
  `Gave Up,Some Author,,,paperback,did-not-finish,2023/02/01,,,0,,,,,,,,1.5,,,,,No`,
  `Undated,Some Author,,,paperback,read,2019/02/01,,,1,tense,fast,,,,,,0.25,,,,,No`,
  `,,,,,read,,,,,,,,,,,,,,,,,`,
].join("\r\n");

describe("StoryGraph export", () => {
  const parsed = parseExport(STORYGRAPH);
  const [piranesi, expanse, fifth, dnf, undated] = parsed.rows;

  it("maps a finished book: dates read, quarter stars, moods, pace, tags", () => {
    expect(parsed.source).toBe("storygraph");
    expect(parsed.skipped).toBe(1);
    expect(piranesi).toEqual({
      sourceId: null,
      title: "Piranesi",
      authors: ["Susanna Clarke"],
      isbn13: "9780316129084",
      pageCount: null,
      publishedYear: null,
      seriesName: null,
      seriesPosition: null,
      status: "finished",
      rating: 9, // 4.25 stars rounds to four and a half
      startedOn: "2021-01-10",
      finishedOn: "2021-01-20",
      readCount: 2,
      format: null,
      review: "So strange.\n\nSo good.",
      reviewHasSpoilers: false,
      shelves: ["favorites", "book-club", "Owned"],
      moods: ["mysterious", "reflective"],
      pace: "slow",
    });
  });

  it("maps the other statuses and formats", () => {
    expect(expanse).toMatchObject({
      title: "Leviathan Wakes",
      seriesName: "The Expanse",
      seriesPosition: 1,
      authors: ["James S.A. Corey", "Ty Franck"],
      isbn13: null,
      status: "reading",
      format: "audiobook",
      startedOn: "2024-02-03",
      finishedOn: null,
    });
    expect(fifth).toMatchObject({ status: "want_to_read", format: "ebook", rating: null });
    expect(dnf).toMatchObject({ status: "did_not_finish", rating: 3 });
    expect(undated).toMatchObject({ status: "finished", finishedOn: null, readCount: 1, rating: 1, moods: ["tense"], pace: "fast" });
    expect(toImportPayload(piranesi, { kind: "isbn", candidate: null }, "storygraph")).toMatchObject({
      goodreads_id: null,
      hardcover_id: null,
      moods: ["mysterious", "reflective"],
      pace: "slow",
    });
  });
});

describe("author lists", () => {
  it("splits names, keeps suffixes together and drops other credits", () => {
    expect(splitAuthors("Hanne Soberg, Lea Marchetti (Illustrator)")).toEqual(["Hanne Soberg"]);
    expect(splitAuthors("Martin Luther King, Jr., Coretta Scott King")).toEqual(["Martin Luther King, Jr.", "Coretta Scott King"]);
    expect(splitAuthors("Jörg Weiss (Translator)")).toEqual(["Jörg Weiss"]);
    expect(splitAuthors("")).toEqual([]);
  });
});

describe("helpers", () => {
  it("reads dates and refuses impossible ones", () => {
    expect(exportDate("2021/3/4")).toBe("2021-03-04");
    expect(exportDate("2021-02-30")).toBeNull();
    expect(exportDate("")).toBeNull();
  });

  it("splits series notes off titles", () => {
    expect(splitSeries("Mort (Discworld, #4)")).toEqual({ title: "Mort", seriesName: "Discworld", seriesPosition: 4 });
    expect(splitSeries("Edgedancer (The Stormlight Archive #2.5)")).toEqual({ title: "Edgedancer", seriesName: "The Stormlight Archive", seriesPosition: 2.5 });
    expect(splitSeries("Dune (40th Anniversary)")).toEqual({ title: "Dune (40th Anniversary)", seriesName: null, seriesPosition: null });
  });

  it("takes an ebook or audiobook edition as how it was read, and a paper one as nothing", () => {
    expect(formatFromBinding("Kindle Edition")).toBe("ebook");
    expect(formatFromBinding("Audio CD")).toBe("audiobook");
    expect(formatFromBinding("Mass Market Paperback")).toBeNull();
    expect(formatFromBinding("Hardcover")).toBeNull();
    expect(formatFromBinding("Unknown Binding")).toBeNull();
  });

  it("cleans review HTML", () => {
    expect(cleanReview("<b>Wow</b> &#8212; good<br />")).toBe("Wow — good");
    expect(cleanReview("  ")).toBeNull();
  });
});

describe("sample editions", () => {
  it("drops the sample label so the real book is matched by title", () => {
    expect(stripSampleLabel("SAMPLER ONLY: Catching Fire")).toEqual({ title: "Catching Fire", sample: true });
    expect(stripSampleLabel("Catching Fire (Sampler)")).toEqual({ title: "Catching Fire", sample: true });
    expect(stripSampleLabel("Preview: The Way of Kings")).toEqual({ title: "The Way of Kings", sample: true });
    expect(stripSampleLabel("The Preview")).toEqual({ title: "The Preview", sample: false });
    const csv = [HEADER, `6148028,"SAMPLER ONLY: Catching Fire (The Hunger Games, #2)",Suzanne Collins,"Collins, Suzanne","",="0439023491",="9780439023498",5,4.3,Scholastic,Paperback,24,2009,2009,,2023/01/02,,,read,,,,1,0`].join("\r\n");
    expect(parseExport(csv).rows[0]).toMatchObject({ title: "Catching Fire", seriesName: "The Hunger Games", seriesPosition: 2, isbn13: null, pageCount: null });
  });
});

describe("matching", () => {
  const row = parseExport(GOODREADS).rows[1]; // The Fifth Season, no ISBN
  const candidate = (title: string, authors: string[]): BookCandidate => ({
    title,
    subtitle: null,
    authors,
    coverUrl: null,
    publishedYear: null,
    pageCount: null,
    isbn13: "9780316229296",
    openLibraryId: "OL17807424W",
    googleBooksId: null,
  });

  it("is sure about the same title and author, ignoring articles and subtitles", () => {
    expect(titleSimilarity("The Fifth Season", "Fifth Season: The Broken Earth")).toBeGreaterThanOrEqual(0.85);
    expect(pickMatch(row, [candidate("The Fifth Season", ["N. K. Jemisin"])]).kind).toBe("sure");
  });

  it("is unsure when only the title matches, and keeps the export's details when nothing does", () => {
    expect(pickMatch(row, [candidate("The Fifth Season", ["Someone Else"])]).kind).toBe("unsure");
    expect(pickMatch(row, [candidate("Gardening for Beginners", ["Someone Else"])])).toEqual({ kind: "own", candidate: null });
  });

  it("builds the database row from the match and the export", () => {
    const match = pickMatch(row, [candidate("The Fifth Season", ["Someone Else"])]);
    const payload = toImportPayload(row, match, "goodreads");
    expect(payload).toMatchObject({
      title: "The Fifth Season",
      isbn13: "9780316229296",
      open_library_id: "OL17807424W",
      goodreads_id: "13497818",
      status: "reading",
      format: "ebook",
      total_pages: 468,
      needs_check: true,
      original: { title: "The Fifth Season", authors: ["N.K. Jemisin"], pages: 468 },
    });
    expect(payload.authors).toEqual(["N.K. Jemisin"]);
    const own = toImportPayload(row, { kind: "own", candidate: null }, "goodreads");
    expect(own).toMatchObject({ title: "The Fifth Season", isbn13: null, open_library_id: null, needs_check: false });
  });
});

describe("title matches keep the reader's names", () => {
  it("uses the export's title and author, not an edition in another script or casing", () => {
    const row = { ...parseExport(GOODREADS).rows[1], title: "Death's End", authors: ["Cixin Liu"] };
    const c: BookCandidate = {
      title: "Death's end",
      subtitle: null,
      authors: ["刘慈欣"],
      coverUrl: "https://covers.openlibrary.org/b/id/1-L.jpg",
      publishedYear: 2010,
      pageCount: 600,
      isbn13: null,
      openLibraryId: "OL1W",
      googleBooksId: null,
    };
    const payload = toImportPayload(row, { kind: "unsure", candidate: c }, "goodreads");
    expect(payload).toMatchObject({ title: "Death's End", authors: ["Cixin Liu"], open_library_id: "OL1W", cover_url: c.coverUrl });
  });
});

describe("Goodreads export from Book Worms", () => {
  it("writes a file our own (and Goodreads') import reads back the same", async () => {
    const { toGoodreadsCsv } = await import("./goodreads-export");
    const csv = toGoodreadsCsv([
      {
        status: "finished",
        format: "audiobook",
        rating: 7,
        review: 'Great, "really"\nloved it',
        review_has_spoilers: true,
        finished_on: "2024-05-06",
        created_at: "2024-01-01T10:00:00Z",
        read_count: 2,
        total_pages: null,
        book: { title: "Mort", authors: ["Terry Pratchett"], isbn13: "9780062225719", goodreads_id: "386372", page_count: 315, published_year: 1987, series_name: "Discworld", series_position: "4.00" },
        shelves: ["Cozy Fantasy"],
      },
      {
        status: "want_to_read",
        format: null,
        rating: null,
        review: null,
        review_has_spoilers: false,
        finished_on: null,
        created_at: "2024-02-01T10:00:00Z",
        read_count: null,
        total_pages: null,
        book: { title: "Piranesi", authors: [], isbn13: null, goodreads_id: null, page_count: null, published_year: null, series_name: null, series_position: null },
        shelves: [],
      },
    ]);
    const { rows } = parseExport(csv);
    expect(rows[0]).toMatchObject({
      sourceId: "386372",
      title: "Mort",
      seriesName: "Discworld",
      seriesPosition: 4,
      authors: ["Terry Pratchett"],
      isbn13: "9780062225719",
      status: "finished",
      rating: 8,
      finishedOn: "2024-05-06",
      readCount: 2,
      format: "audiobook",
      review: 'Great, "really"\nloved it',
      reviewHasSpoilers: true,
      shelves: ["cozy-fantasy"],
    });
    expect(rows[1]).toMatchObject({ title: "Piranesi", status: "want_to_read", isbn13: null, rating: null, shelves: [] });
  });

  it("never writes a cell a spreadsheet would run as a formula", async () => {
    const { goodreadsRow } = await import("./goodreads-export");
    const row = goodreadsRow({
      status: "finished",
      format: null,
      rating: null,
      review: "@SUM(1+1)",
      review_has_spoilers: false,
      finished_on: null,
      created_at: "2024-01-01T10:00:00Z",
      read_count: 1,
      total_pages: null,
      book: { title: '=HYPERLINK("https://evil.example","Click")', authors: ["+Someone", "-Other"], isbn13: '1"),A1', goodreads_id: null, page_count: null, published_year: null, series_name: null, series_position: null },
      shelves: [],
    });
    expect(row[1]).toBe(`'=HYPERLINK("https://evil.example","Click")`);
    expect(row[2]).toBe("'+Someone");
    expect(row[6]).toBe('=""');
    expect(row[19]).toBe("'@SUM(1+1)");
    for (const cell of row.filter((_, i) => i !== 6)) expect(cell).not.toMatch(/^[=+@]/);
  });
});

describe("hostile files", () => {
  it("cleans a review full of unclosed tags quickly", () => {
    const started = Date.now();
    expect(cleanReview("<".repeat(1_000_000))).toBe("<".repeat(5000));
    expect(Date.now() - started).toBeLessThan(1000);
  });
});
