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
  splitSeries,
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
      format: "physical",
      pageCount: 561,
      publishedYear: 2011,
      review: "Loved it.\n\nHolden & crew!",
      reviewHasSpoilers: true,
      shelves: ["sci-fi", "favourites"],
    });
  });

  it("maps currently reading, to-read, DNF and a custom exclusive shelf", () => {
    expect(fifth).toMatchObject({ status: "reading", isbn13: null, rating: null, format: "ebook", finishedOn: null, readCount: null, shelves: [] });
    expect(piranesi).toMatchObject({ status: "want_to_read", format: "physical" });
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

  it("rejects files that aren't Goodreads exports", () => {
    expect(() => parseExport("Title,Author\nX,Y")).toThrow(ImportFileError);
    expect(detectSource(["Title", "Authors", "ISBN/UID", "Read Status", "Star Rating"])).toBe("storygraph");
    expect(() => parseExport("Title,Authors,ISBN/UID,Read Status,Star Rating\nX,Y,,read,4")).toThrow(/StoryGraph/);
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

  it("guesses formats from bindings", () => {
    expect(formatFromBinding("Kindle Edition")).toBe("ebook");
    expect(formatFromBinding("Audio CD")).toBe("audiobook");
    expect(formatFromBinding("Mass Market Paperback")).toBe("physical");
    expect(formatFromBinding("Unknown Binding")).toBeNull();
  });

  it("cleans review HTML", () => {
    expect(cleanReview("<b>Wow</b> &#8212; good<br />")).toBe("Wow — good");
    expect(cleanReview("  ")).toBeNull();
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
    const own = toImportPayload(row, { kind: "own", candidate: null }, "goodreads");
    expect(own).toMatchObject({ title: "The Fifth Season", isbn13: null, open_library_id: null, needs_check: false });
  });
});
