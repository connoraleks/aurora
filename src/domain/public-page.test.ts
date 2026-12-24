import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { PUBLIC_PAGE_HINT, PUBLIC_PAGE_ONLY_ME, finishedHeading, parsePublicPage, publicLibraryCard, publicPageHint, usernameFromPath } from "./public-page";

const book = (n: number, over: object = {}) => ({ id: `00000000-0000-4000-8000-00000000000${n}`, title: `Book ${n}`, authors: ["A. Writer"], cover_url: null, ...over });
const sent = {
  username: "sam",
  name: "Sam Whitlock",
  avatar_url: null,
  bookplate: null,
  since: 2025,
  books: 40,
  portrait: null,
  theme: {},
  theme_book: null,
  top_books: [book(1), book(2)],
  reading: [book(3, { percent: 31 })],
  finished: [book(4, { rating: 9 }), book(5, { rating: null })],
  dates_hidden: false,
};

describe("the page anyone can open", () => {
  it("reads what the database sent", () => {
    const page = parsePublicPage(sent)!;
    expect(page).toMatchObject({ username: "sam", name: "Sam Whitlock", since: 2025, books: 40, headline: null, datesHidden: false });
    expect(page.space.top_books.map((b) => b.title)).toEqual(["Book 1", "Book 2"]);
    expect(page.reading).toEqual([expect.objectContaining({ title: "Book 3", percent: 31 })]);
    expect(page.finished.map((b) => b.rating)).toEqual([9, null]);
  });

  it("is closed for anything that isn't a page", () => {
    for (const raw of [null, undefined, [], "sam", {}, { username: "sam" }]) expect(parsePublicPage(raw)).toBeNull();
  });

  it("leaves out rows it can't read and keeps percents within the book", () => {
    const page = parsePublicPage({ ...sent, reading: [book(1, { percent: 140 }), { title: 3 }, null], finished: "none", top_books: null })!;
    expect(page.reading.map((b) => b.percent)).toEqual([100]);
    expect(page.finished).toEqual([]);
    expect(page.space.top_books).toEqual([]);
  });

  it("says best rated instead of latest when the reader hides their dates", () => {
    expect(finishedHeading({ datesHidden: false })).toBe("Latest books");
    expect(finishedHeading({ datesHidden: true })).toBe("Books they rated highest");
  });

  it("makes the reader's library card for the link's preview", () => {
    expect(publicLibraryCard(parsePublicPage(sent)!)).toEqual({
      name: "Sam Whitlock",
      username: "sam",
      since: 2025,
      headline: null,
      books: 40,
      favorites: [
        { title: "Book 1", coverUrl: null },
        { title: "Book 2", coverUrl: null },
      ],
    });
  });

  it("explains the switch, and why it can't open an Only me page", () => {
    expect(publicPageHint("friends")).toBe(PUBLIC_PAGE_HINT);
    expect(publicPageHint("only_me")).toBe(PUBLIC_PAGE_ONLY_ME);
  });

  it("knows a person's page from any other address", () => {
    expect(usernameFromPath("/people/sam_reader")).toBe("sam_reader");
    expect(usernameFromPath("/people/Sam/")).toBe("sam");
    for (const path of ["/people", "/people/", "/people/ab", "/people/sam/notes", "/people/sam%2Fnotes", "/people/a-b-c", "/books/sam", "//people/sam"]) expect(usernameFromPath(path), path).toBeNull();
  });
});

describe("the iPhone app's copy", () => {
  const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/PublicPage.swift"), "utf8");
  it("says the same things", () => {
    for (const line of ["Let anyone open my page", PUBLIC_PAGE_HINT, PUBLIC_PAGE_ONLY_ME, "Latest books", "Books they rated highest"]) expect(swift).toContain(`"${line}"`);
  });
});
