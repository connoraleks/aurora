import { describe, expect, it } from "vitest";
import { parseSpace } from "./profile-space";
import {
  PANELS,
  PROMPTS,
  cleanNames,
  panelsToStore,
  parsePrompts,
  promptLabel,
  resolvePanels,
  reviewExcerpt,
  shelfCount,
  suggestNames,
  visiblePanels,
} from "./profile-showcase";

describe("profile showcase", () => {
  it("starts a page in the usual order with nothing hidden", () => {
    const panels = resolvePanels([], []);
    expect(panels.order).toEqual([...PANELS]);
    expect(visiblePanels(panels)).toEqual([...PANELS]);
    expect(panelsToStore(panels)).toEqual({ order: [], hidden: [] });
  });

  it("keeps the owner's order and drops what it doesn't know", () => {
    const panels = resolvePanels(["quotes", "top_books", "quotes", "playlist", 7], ["guestbook", "nope"]);
    expect(panels.order[0]).toBe("quotes");
    expect(panels.order.indexOf("quotes")).toBeLessThan(panels.order.indexOf("top_books"));
    expect(panels.order).toHaveLength(PANELS.length);
    expect(new Set(panels.order).size).toBe(PANELS.length);
    expect(panels.hidden).toEqual(["guestbook"]);
    expect(visiblePanels(panels)).not.toContain("guestbook");
    expect(panelsToStore(panels).order).toEqual(panels.order);
  });

  it("puts a panel added since the page was arranged right after the one it usually follows", () => {
    // A page arranged before the reader portrait existed: every panel of the time, reading moved up.
    const before = ["reading", "theme_book", "top_books", "favorites", "prompts", "achievements", "review", "shelf", "bookcase", "quotes", "guestbook"];
    expect(resolvePanels(before, []).order).toEqual(["reading", "portrait", ...before.slice(1)]);
    // The usual first panel has nothing to follow: it goes last, and the owner's first stays first.
    const headless = resolvePanels(before.filter((k) => k !== "theme_book"), []).order;
    expect(headless.slice(0, 2)).toEqual(["reading", "portrait"]);
    expect(headless.at(-1)).toBe("theme_book");
  });

  it("tidies favorite names: one of each, five at most", () => {
    expect(cleanNames(["  Ursula K.   Le Guin ", "ursula k. le guin", "", "Susanna Clarke"])).toEqual(["Ursula K. Le Guin", "Susanna Clarke"]);
    expect(cleanNames(["a", "b", "c", "d", "e", "f"])).toHaveLength(5);
    expect(cleanNames(["x".repeat(80)])[0]).toHaveLength(60);
  });

  it("keeps up to three answers to known questions", () => {
    expect(
      parsePrompts([
        { key: "comfort_read", answer: "  The   Hobbit " },
        { key: "hot_take", answer: " " },
        { key: "comfort_read", answer: "Again" },
        { key: "favorite_color", answer: "Blue" },
        "gift",
        { key: "gift", answer: "Piranesi" },
        { key: "next", answer: "Dune" },
        { key: "snack", answer: "Tea" },
      ]),
    ).toEqual([
      { key: "comfort_read", answer: "The Hobbit" },
      { key: "gift", answer: "Piranesi" },
      { key: "next", answer: "Dune" },
    ]);
    expect(parsePrompts(null)).toEqual([]);
    expect(promptLabel("gift")).toBe("The book I give everyone");
    expect(new Set(PROMPTS.map((p) => p.key)).size).toBe(PROMPTS.length);
  });

  it("suggests the names that come up most, leaving out the chosen ones", () => {
    const authors = ["Brandon Sanderson", "Susanna Clarke", "Brandon Sanderson", "N. K. Jemisin", "susanna clarke", "Brandon Sanderson"];
    expect(suggestNames(authors, ["n. k. jemisin"])).toEqual(["Brandon Sanderson", "Susanna Clarke"]);
    expect(suggestNames(authors, [], 1)).toEqual(["Brandon Sanderson"]);
  });

  it("cuts a long review at a word", () => {
    expect(reviewExcerpt("Short and sweet.")).toEqual({ text: "Short and sweet.", cut: false });
    const long = reviewExcerpt("word ".repeat(300));
    expect(long.cut).toBe(true);
    expect(long.text.length).toBeLessThanOrEqual(601);
    expect(long.text.endsWith("word…")).toBe(true);
  });

  it("counts a shelf's books", () => {
    expect(shelfCount(1)).toBe("1 book");
    expect(shelfCount(12)).toBe("12 books");
  });

  it("parses the showcase fields profile_space() returns", () => {
    const s = parseSpace({
      theme: {},
      panels: { order: ["favorites"], hidden: ["quotes"] },
      favorites: { authors: ["Susanna Clarke", 4], series: ["Earthsea"] },
      prompts: [{ key: "gift", answer: "Piranesi" }],
      featured_review: { id: "a", title: "Dune", authors: ["Frank Herbert"], cover_url: null, rating: 9, review: "Sand.", has_spoilers: true },
      featured_shelf: { id: "s", name: "Cozy", description: "", count: 14, books: [{ id: "b", title: "Emma" }, { nope: 1 }] },
    });
    expect(s.panels.order[0]).toBe("favorites");
    expect(s.panels.hidden).toEqual(["quotes"]);
    expect(s.favorites).toEqual({ authors: ["Susanna Clarke"], series: ["Earthsea"] });
    expect(s.prompts).toEqual([{ key: "gift", answer: "Piranesi" }]);
    expect(s.featured_review).toMatchObject({ id: "a", rating: 9, review: "Sand.", has_spoilers: true });
    expect(s.featured_shelf).toMatchObject({ id: "s", name: "Cozy", description: null, count: 14 });
    expect(s.featured_shelf?.books.map((b) => b.title)).toEqual(["Emma"]);
    // A review without words, or a page from before the migration, shows nothing new.
    expect(parseSpace({ featured_review: { id: "a", title: "Dune", review: " " } }).featured_review).toBeNull();
    expect(parseSpace({}).panels.order).toEqual([...PANELS]);
  });
});
