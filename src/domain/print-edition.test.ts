import { describe, expect, it } from "vitest";
import { isPrintFormat, printEditions, printIsbn, workOfIsbn } from "./print-edition";

const HARD = "9780593135204";
const SOFT = "9780593135228";
const LONDON = "9781529100617";
const book = { title: "Project Hail Mary", isbn13: null };

const entry = (isbn: string, more: Record<string, unknown> = {}) => ({
  title: "Project Hail Mary", isbn_13: [isbn], physical_format: "Paperback", languages: [{ key: "/languages/eng" }], publishers: ["Ballantine Books"], publish_date: "May 04, 2021", ...more,
});
const pick = (entries: unknown[], isbn13: string | null = null) => printIsbn({ ...book, isbn13 }, printEditions({ entries }), 2027);

describe("what's printed on paper", () => {
  it.each(["Hardcover", "hardback", "Paperback", "Trade Paperback", "Mass Market Paperback", "Softcover", "Library Binding", "Hardcover (Large Print)", "Pbk.", "Board book"])("%s is", (format) => {
    expect(isPrintFormat(format)).toBe(true);
  });

  it.each([null, "", "eBook", "ebook", "Epub", "Kindle Edition", "Electronic resource", "Audio CD", "MP3 CD", "CD Audiobook", "[sound recording] /", "Audiobook (hardcover case)", "paperback + ebook", "Unknown Binding"])("%s isn't", (format) => {
    expect(isPrintFormat(format)).toBe(false);
  });
});

describe("which print edition a shop is asked for", () => {
  it("is the catalog's own when that's one of them, and else the newest", () => {
    const both = [entry(HARD, { physical_format: "Hardcover" }), entry(SOFT, { publish_date: "2022" })];
    expect(pick(both)).toBe(SOFT);
    expect(pick(both, HARD)).toBe(HARD);
  });

  it("is never an ebook or an audiobook, though the catalog has that one's number", () => {
    expect(pick([entry(HARD, { physical_format: "eBook" }), entry(SOFT)], HARD)).toBe(SOFT);
    expect(pick([entry(HARD, { physical_format: "Audio CD" })], HARD)).toBeNull();
    // Two records of one book that don't agree.
    expect(pick([entry(HARD, { physical_format: "eBook" }), entry(HARD)])).toBeNull();
  });

  it("is one that doesn't say how it's bound only when somebody has held it", () => {
    const unsaid = { physical_format: undefined };
    expect(pick([entry(HARD, unsaid)])).toBeNull();
    expect(pick([entry(HARD, { ...unsaid, source_records: ["bwb:9780593135204"] })])).toBeNull();
    expect(pick([entry(HARD, { ...unsaid, source_records: ["bwb:9780593135204", "promise:bwb_daily_pallets_2024-07-18:W9-ASZ-704"] })])).toBe(HARD);
    expect(pick([entry(HARD, { ...unsaid, source_records: ["ia:projecthailmary0000weir"] })])).toBe(HARD);
    expect(pick([entry(HARD, { ...unsaid, source_records: ["ia:x"], publishers: ["Random House Audio"] })])).toBeNull();
  });

  it("is never one that's sold outside the US, which an American shop has no page for", () => {
    expect(pick([entry(LONDON)])).toBeNull();
    expect(pick([entry("9781526612519", { title: "Project Hail Mary", publishers: ["Bloomsbury Publishing"] })])).toBeNull();
    expect(pick([entry(HARD, { publish_places: ["London, UK"] })])).toBeNull();
    expect(pick([entry(HARD, { publishers: ["Penguin Books, Limited"] })])).toBeNull();
    expect(pick([entry(HARD, { publishers: ["Vintage Books Canada"] })])).toBeNull();
    expect(pick([entry(HARD, { publish_places: ["New York", "London"] })])).toBe(HARD);
  });

  it("is rather one that's said to be American", () => {
    expect(pick([entry(HARD, { publish_places: ["New York, USA"] }), entry(SOFT, { publish_date: "2023" })])).toBe(HARD);
    expect(pick([entry(HARD, { publish_country: "nyu" }), entry(SOFT, { publish_date: "2023" })])).toBe(HARD);
    expect(pick([entry(HARD, { publish_country: "enk" }), entry(SOFT, { publish_date: "2023" })])).toBe(SOFT);
  });

  it("is rather one that says how it's bound, as large print often doesn't", () => {
    const unsaid = entry(HARD, { physical_format: undefined, publish_country: "nyu", publish_date: "2024", source_records: ["promise:bwb_x"] });
    expect(pick([unsaid, entry(SOFT)])).toBe(SOFT);
    expect(pick([unsaid])).toBe(HARD);
  });

  it("is never one that somebody printed through Amazon, which only Amazon sells", () => {
    expect(pick([entry(HARD, { publishers: ["Independently Published"] })])).toBeNull();
    expect(pick([entry(HARD, { publishers: ["CreateSpace Independent Publishing Platform"] })])).toBeNull();
  });

  it("is never one in another language, of another book, too old, or without a number that's right", () => {
    expect(pick([entry(SOFT, { languages: [{ key: "/languages/spa" }] })])).toBeNull();
    expect(pick([entry("9783453321342", { languages: undefined })])).toBeNull();
    expect(pick([entry(SOFT, { title: "Summary of Project Hail Mary" })])).toBeNull();
    expect(pick([entry(SOFT, { title: undefined })])).toBeNull();
    expect(pick([entry(SOFT, { publish_date: "1987" }), entry(HARD, { publish_date: undefined })])).toBeNull();
    expect(pick([entry("9780593135229"), entry("no number"), { ...entry(SOFT), isbn_13: undefined }])).toBeNull();
    expect(pick([entry(SOFT, { languages: [{ key: "/languages/eng" }, { key: "/languages/spa" }] })])).toBe(SOFT);
  });

  it("is in large print, signed or a library's binding only when there's nothing else", () => {
    const large = entry(HARD, { physical_format: "Hardcover Large Print", publish_date: "2026" });
    expect(pick([large, entry(SOFT)], HARD)).toBe(SOFT);
    expect(pick([large])).toBe(HARD);
  });

  it("is none when Open Library says nothing, or something odd", () => {
    for (const json of [undefined, null, {}, { entries: "no" }, { entries: [null, 4, "x", {}] }]) expect(printIsbn(book, printEditions(json), 2027)).toBeNull();
  });
});

describe("the work an ISBN belongs to", () => {
  it("is asked for when the catalog doesn't know it", () => {
    const answer = (works: unknown) => ({ [`ISBN:${HARD}`]: { details: { works } } });
    expect(workOfIsbn(answer([{ key: "/works/OL21745884W" }]), HARD)).toBe("OL21745884W");
    expect(workOfIsbn(answer([{ key: "/authors/OL1A" }]), HARD)).toBeNull();
    expect(workOfIsbn({}, HARD)).toBeNull();
    expect(workOfIsbn(null, HARD)).toBeNull();
  });
});
