import { describe, expect, it } from "vitest";
import { AUDIBLE_SHELF, audibleCsv, audibleDay, audibleFileKind, audibleSeconds, audibleZip, STARTED_SHELF } from "./audible-export";
import { readExportFile } from "./export-file";
import { ImportFileError, summarize, toImportPayload } from "./imports";
import { isZip, readZip } from "./zip";

// Amazon doesn't publish the columns. These follow what other apps report from real exports
// (Library: title, authors, series, length, purchase date, finished; Listening History: one
// row per stretch with the day, time spent, positions and ASIN), in Amazon's usual spellings.
const LIBRARY = [
  "ASIN,Title,Subtitle,Authors,Narrators,Series,Length Minutes,Purchase Date,Is Finished,Ownership Type",
  'B002V0QK4C,Leviathan Wakes (Unabridged),,"James S. A. Corey",Jefferson Mays,"The Expanse, Book 1",1260,2019-03-01,true,Purchased',
  "B08G9PRS1K,Project Hail Mary,,Andy Weir,Ray Porter,,970,2021-05-04,false,Purchased",
  "B00B5HZGUG,The Name of the Wind,Kingkiller Chronicle Book 1,Patrick Rothfuss,Nick Podehl,The Kingkiller Chronicle #1,1660,2015-01-01,false,Purchased",
  "B0000000AA,Unheard Book,,Some Writer,,,600,2022-02-02,false,Purchased",
  "B0000000SS,Free Sample Thing,,Sample Writer,,,10,2022-02-02,false,Sample",
].join("\n");

const LISTENING = [
  "ASIN,Product Name,Start Date,Event Duration Milliseconds,Start Position Milliseconds,End Position Milliseconds,Audio Type",
  // Leviathan Wakes: heard over a year ago, finished.
  "B002V0QK4C,Leviathan Wakes,2024-01-05,3600000,0,3600000,FullTitle",
  "B002V0QK4C,Leviathan Wakes,2024-02-20,3600000,72000000,75600000,FullTitle",
  // Project Hail Mary: started recently, about half way (485 of 970 minutes).
  "B08G9PRS1K,Project Hail Mary,2026-11-01,1800000,0,1800000,FullTitle",
  "B08G9PRS1K,Project Hail Mary,2026-12-10,1800000,27300000,29100000,FullTitle",
  // Name of the Wind: a stretch long ago, never finished.
  "B00B5HZGUG,The Name of the Wind,2020-06-01,1200000,0,1200000,FullTitle",
  // A sample heard: not a book.
  "B0000000ZZ,Some Sample,2026-12-01,300000,0,300000,Sample",
].join("\n");

const enc = (text: string) => new TextEncoder().encode(text);

/** A zip of the given files, deflated (method 8) or stored (method 0). */
async function makeZip(files: { name: string; data: Uint8Array }[], deflate = true): Promise<Uint8Array> {
  const parts: Uint8Array[] = [];
  const central: Uint8Array[] = [];
  let offset = 0;
  for (const f of files) {
    const body = deflate
      ? new Uint8Array(await new Response(new Blob([f.data as BlobPart]).stream().pipeThrough(new CompressionStream("deflate-raw"))).arrayBuffer())
      : f.data;
    const name = enc(f.name);
    const local = new Uint8Array(30 + name.length);
    const lv = new DataView(local.buffer);
    lv.setUint32(0, 0x04034b50, true);
    lv.setUint16(8, deflate ? 8 : 0, true);
    lv.setUint32(18, body.length, true);
    lv.setUint32(22, f.data.length, true);
    lv.setUint16(26, name.length, true);
    local.set(name, 30);
    const c = new Uint8Array(46 + name.length);
    const cv = new DataView(c.buffer);
    cv.setUint32(0, 0x02014b50, true);
    cv.setUint16(10, deflate ? 8 : 0, true);
    cv.setUint32(20, body.length, true);
    cv.setUint32(24, f.data.length, true);
    cv.setUint16(28, name.length, true);
    cv.setUint32(42, offset, true);
    c.set(name, 46);
    central.push(c);
    parts.push(local, body);
    offset += local.length + body.length;
  }
  const centralSize = central.reduce((n, c) => n + c.length, 0);
  const end = new Uint8Array(22);
  const ev = new DataView(end.buffer);
  ev.setUint32(0, 0x06054b50, true);
  ev.setUint16(8, files.length, true);
  ev.setUint16(10, files.length, true);
  ev.setUint32(12, centralSize, true);
  ev.setUint32(16, offset, true);
  const all = [...parts, ...central, end];
  const out = new Uint8Array(all.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of all) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}

describe("zip", () => {
  it("reads deflated and stored entries", async () => {
    for (const deflate of [true, false]) {
      const zip = await makeZip([{ name: "Audible/Library.csv", data: enc("hello, world") }], deflate);
      expect(isZip(zip)).toBe(true);
      const entries = await readZip(zip);
      expect(entries.map((e) => [e.name, new TextDecoder().decode(e.bytes)])).toEqual([["Audible/Library.csv", "hello, world"]]);
    }
  });

  it("refuses a cut-short file", async () => {
    const zip = await makeZip([{ name: "a.csv", data: enc("x") }]);
    await expect(readZip(zip.subarray(0, zip.length - 10))).rejects.toThrow(/cut short/);
  });
});

describe("audible units", () => {
  it("reads days in the forms exports use", () => {
    expect(audibleDay("2024-05-14")).toBe("2024-05-14");
    expect(audibleDay("2024-05-14T23:10:00Z")).toBe("2024-05-14");
    expect(audibleDay("2024-05-14 08:00:00")).toBe("2024-05-14");
    expect(audibleDay("05/14/2024")).toBe("2024-05-14");
    expect(audibleDay("1715644800000")).toBe("2024-05-14");
    expect(audibleDay("2024-02-30")).toBeNull();
    expect(audibleDay("")).toBeNull();
  });

  it("reads lengths and positions by the column's unit", () => {
    expect(audibleSeconds("3600000", "Event Duration Milliseconds", "ms")).toBe(3600);
    expect(audibleSeconds("970", "Length Minutes", "min")).toBe(58200);
    expect(audibleSeconds("90", "Duration Seconds", "ms")).toBe(90);
    expect(audibleSeconds("10 hrs and 5 mins", "Length", "min")).toBe(36300);
    expect(audibleSeconds("10:05:00", "Length", "min")).toBe(36300);
    expect(audibleSeconds("970", "Length", "min")).toBe(58200);
    expect(audibleSeconds("1500", "Duration", "ms")).toBe(2);
    expect(audibleSeconds("", "Length", "min")).toBeNull();
  });
});

describe("audible files", () => {
  it("tells the library from the listening log", () => {
    expect(audibleFileKind("Audible.Library/Library.csv", LIBRARY.split("\n")[0].split(","))).toBe("library");
    expect(audibleFileKind("Listening History.csv", LISTENING.split("\n")[0].split(","))).toBe("listening");
    // Name aside, columns alone are enough.
    expect(audibleFileKind("File_000.csv", LISTENING.split("\n")[0].split(","))).toBe("listening");
    expect(audibleFileKind("export.csv", ["ASIN", "Title"])).toBe("library");
    expect(audibleFileKind("orders.csv", ["Order ID", "Total"])).toBeNull();
  });

  it("turns library and listening history into finished, reading and want-to-read books", async () => {
    const zip = await makeZip([
      { name: "Audible/Library.csv", data: enc(LIBRARY) },
      { name: "Audible/Listening History.csv", data: enc(LISTENING) },
      { name: "Audible/Ratings.csv", data: enc("Something,Else\n1,2") },
    ]);
    const parsed = await readExportFile(zip, "File_000");
    expect(parsed.source).toBe("audible");
    const byTitle = Object.fromEntries(parsed.rows.map((r) => [r.title, r]));
    expect(Object.keys(byTitle).sort()).toEqual(["Leviathan Wakes", "Project Hail Mary", "The Name of the Wind", "Unheard Book"]);

    expect(byTitle["Leviathan Wakes"]).toMatchObject({
      asin: "B002V0QK4C",
      authors: ["James S. A. Corey"],
      seriesName: "The Expanse",
      seriesPosition: 1,
      status: "finished",
      startedOn: "2024-01-05",
      finishedOn: "2024-02-20",
      readCount: 1,
      format: "audiobook",
      audioSeconds: 75600,
      shelves: [AUDIBLE_SHELF],
    });
    expect(byTitle["Project Hail Mary"]).toMatchObject({ status: "reading", startedOn: "2026-11-01", finishedOn: null, progressPercent: 50 });
    // Heard years before the newest listen and never finished: not "Reading".
    expect(byTitle["The Name of the Wind"]).toMatchObject({
      status: "want_to_read",
      startedOn: null,
      seriesName: "The Kingkiller Chronicle",
      seriesPosition: 1,
      shelves: [AUDIBLE_SHELF, STARTED_SHELF],
    });
    expect(byTitle["Unheard Book"]).toMatchObject({ status: "want_to_read", progressPercent: null });
    expect(summarize(parsed.rows)).toMatchObject({ total: 4, finished: 1, reading: 1, wantToRead: 2 });
  });

  it("works from the listening log alone, leaving authors for the catalog", () => {
    const parsed = audibleCsv("Listening History.csv", LISTENING);
    expect(parsed?.rows.find((r) => r.asin === "B08G9PRS1K")).toMatchObject({ title: "Project Hail Mary", authors: [], status: "reading", progressPercent: null });
    // Without the library's lengths and finished flags, an old finished book looks merely started.
    expect(parsed?.rows.find((r) => r.asin === "B002V0QK4C")).toMatchObject({ status: "want_to_read", shelves: [AUDIBLE_SHELF, STARTED_SHELF] });
    expect(parsed?.rows).toHaveLength(3);
  });

  it("reads a zip nested in Amazon's full download", async () => {
    const inner = await makeZip([{ name: "Library.csv", data: enc(LIBRARY) }]);
    const outer = await makeZip([
      { name: "Retail.OrderHistory.1/Retail.OrderHistory.1.csv", data: enc("Order ID,Total\n1,2") },
      { name: "Audible.zip", data: inner },
    ]);
    const parsed = await audibleZip(outer);
    expect(parsed.rows).toHaveLength(4);
  });

  it("says so when a zip has no Audible files", async () => {
    const zip = await makeZip([{ name: "Retail.OrderHistory.1.csv", data: enc("Order ID,Total\n1,2") }]);
    await expect(readExportFile(zip, "x.zip")).rejects.toThrow(ImportFileError);
  });

  it("still reads a Goodreads export named like a library file", async () => {
    const goodreads =
      "Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies\n" +
      `1,"Piranesi",Susanna Clarke,"Clarke, Susanna","",="",="",0,4.2,Bloomsbury,Hardcover,272,2020,2020,,2023/02/02,"to-read",,to-read,,,,0,0`;
    const parsed = await readExportFile(enc(goodreads), "goodreads_library_export.csv");
    expect(parsed.source).toBe("goodreads");
  });

  it("sends the ASIN, length and place to import_book", async () => {
    const parsed = await readExportFile(enc(LIBRARY), "Library.csv");
    const row = parsed.rows.find((r) => r.asin === "B002V0QK4C")!;
    const payload = toImportPayload(row, { kind: "own", candidate: null }, "audible");
    expect(payload).toMatchObject({ audible_asin: "B002V0QK4C", audio_seconds: 75600, external_id: "B002V0QK4C", goodreads_id: null, status: "finished" });
  });
});
