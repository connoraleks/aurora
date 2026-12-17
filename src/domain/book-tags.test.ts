import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { NO_TAGS, TAGS_PER_BOOK, TAG_MAX, cleanTag, filterByTag, knownSpelling, parseTagParam, tagIndex, tagKey, tagProblem, tagSuggestions, tagsLine } from "./book-tags";

describe("a tag", () => {
  it("is one tidy line without commas", () => {
    expect(cleanTag("  comfort \n  read ")).toBe("comfort read");
    expect(cleanTag("one, two")).toBe("one two");
    expect(cleanTag(" , ")).toBe("");
  });

  it("holds 24 characters, counted as the database counts them", () => {
    expect(cleanTag("x".repeat(40))).toHaveLength(TAG_MAX);
    expect(Array.from(cleanTag("📚".repeat(30)))).toHaveLength(TAG_MAX);
    expect(cleanTag(`${"x".repeat(23)} tail`)).toBe("x".repeat(23));
  });

  it("is the same tag whatever its capitals", () => {
    expect(tagKey("Beach")).toBe(tagKey(" beach "));
    expect(tagKey("Beach")).not.toBe(tagKey("Beach read"));
  });

  it("says why it can't go on a book", () => {
    expect(tagProblem("  ", [])).toBe("Type a tag first.");
    expect(tagProblem("beach", ["Beach"])).toBe("This book already has that tag.");
    expect(tagProblem("new", Array.from({ length: TAGS_PER_BOOK }, (_, i) => `tag ${i}`))).toBe("A book can have up to 10 tags.");
    expect(tagProblem("new", ["Beach"])).toBeNull();
  });
});

const RAW = { a: ["comfort read", "Beach"], b: ["beach", "cried"], c: ["Beach"], d: [], e: "nope", f: [12, "  "] };

describe("your tags", () => {
  it("are read by copy and counted, capitals aside, in the spelling most books use", () => {
    const index = tagIndex(RAW);
    expect(index.byEntry).toEqual({ a: ["comfort read", "Beach"], b: ["beach", "cried"], c: ["Beach"] });
    expect(index.all).toEqual([
      { tag: "Beach", books: 3 },
      { tag: "comfort read", books: 1 },
      { tag: "cried", books: 1 },
    ]);
    expect(tagIndex(null)).toEqual(NO_TAGS);
    expect(tagIndex([1, 2])).toEqual(NO_TAGS);
  });

  it("keep the spelling you already use", () => {
    const { all } = tagIndex(RAW);
    expect(knownSpelling(all, " beach ")).toBe("Beach");
    expect(knownSpelling(all, "Rainy day")).toBe("Rainy day");
  });

  it("are offered for a book that doesn't have them, narrowed by what's typed", () => {
    const { all } = tagIndex(RAW);
    expect(tagSuggestions(all, ["beach"])).toEqual(["comfort read", "cried"]);
    expect(tagSuggestions(all, [], "CR")).toEqual(["cried"]);
    expect(tagSuggestions(all, [], "", 1)).toEqual(["Beach"]);
  });

  it("filter the Library", () => {
    const index = tagIndex(RAW);
    const entries = [{ id: "a" }, { id: "b" }, { id: "c" }, { id: "z" }];
    expect(filterByTag(entries, index, "BEACH").map((e) => e.id)).toEqual(["a", "b", "c"]);
    expect(filterByTag(entries, index, "cried").map((e) => e.id)).toEqual(["b"]);
    expect(filterByTag(entries, index, null)).toHaveLength(4);
    expect(parseTagParam("beach", index.all)).toBe("Beach");
    expect(parseTagParam("unknown", index.all)).toBeNull();
    expect(parseTagParam(["beach"], index.all)).toBeNull();
  });

  it("are listed on the book's page", () => {
    expect(tagsLine(["comfort read", "Beach"])).toBe("comfort read, Beach");
    expect(tagsLine([])).toBe("Add a tag");
  });
});

describe("the same rules everywhere", () => {
  it("has the limits in the migration and the iPhone app", () => {
    const sql = readFileSync(join(process.cwd(), "supabase/migrations/20270220000100_book_tags.sql"), "utf8");
    expect(sql).toContain(`char_length(tag) between 1 and ${TAG_MAX}`);
    expect(sql).toContain(`>= ${TAGS_PER_BOOK} then`);
    const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/BookTags.swift"), "utf8");
    expect(swift).toContain(`static let tagMax = ${TAG_MAX}`);
    expect(swift).toContain(`static let perBook = ${TAGS_PER_BOOK}`);
  });
});
