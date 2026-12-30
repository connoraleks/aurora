import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  BACKDROPS,
  THEME_BOOK_HINT,
  addFavorite,
  backdropBooks,
  cleanLine,
  coverGlowLine,
  guestbookError,
  moveBook,
  parseSpace,
  parseTheme,
  statusAge,
  statusUntil,
  type SpaceBook,
} from "./profile-space";
import { noteTime } from "./note-time";

describe("profile space", () => {
  it("parses what profile_space() returns", () => {
    const s = parseSpace({
      status: { text: "Ch. 32", set_at: "2026-12-14T10:00:00Z", pinned: false },
      theme: { backdrop: "rain", accent: "sage", font: "mono" },
      shows_books: true,
      top_books: [{ id: "a", title: "Piranesi", authors: ["Susanna Clarke"], cover_url: null }, { nope: true }],
      theme_book: { id: "b", title: "Dune", authors: [], cover_url: "x", note: "" },
    });
    expect(s.status?.text).toBe("Ch. 32");
    expect(s.theme).toEqual({ backdrop: "rain", accent: "sage", font: "mono", accentColor: null, backdropColor: null, cards: "match", cardColor: null });
    expect(s.top_books.map((b) => b.title)).toEqual(["Piranesi"]);
    expect(s.theme_book).toMatchObject({ id: "b", note: null });
  });

  it("falls back to an empty page across a block or before the migration", () => {
    expect(parseSpace(null)).toMatchObject({ status: null, top_books: [], shows_books: false });
    expect(parseTheme({ backdrop: "neon", accent: "rose" })).toEqual({ backdrop: "glow", accent: "rose", font: "serif", accentColor: null, backdropColor: null, cards: "match", cardColor: null });
  });

  it("reads custom colors, and only allows Custom with a valid color", () => {
    expect(parseTheme({ backdrop: "custom", accent: "custom", backdrop_color: "#2F6F73", accent_color: "5b8def" })).toMatchObject({
      backdrop: "custom",
      accent: "custom",
      backdropColor: "#2f6f73",
      accentColor: "#5b8def",
    });
    expect(parseTheme({ backdrop: "custom", accent: "custom", accent_color: "blue" })).toMatchObject({ backdrop: "glow", accent: "cream" });
  });

  it("reads the cards, and only allows Custom cards with a valid color", () => {
    expect(parseTheme({ card_style: "accent" })).toMatchObject({ cards: "accent", cardColor: null });
    expect(parseTheme({ card_style: "custom", card_color: "#6B4A7A" })).toMatchObject({ cards: "custom", cardColor: "#6b4a7a" });
    expect(parseTheme({ card_style: "custom", card_color: "purple" })).toMatchObject({ cards: "match", cardColor: null });
    expect(parseTheme({ card_style: "marble", card_color: "#6b4a7a" })).toMatchObject({ cards: "match", cardColor: null });
  });

  it("picks the books a theme glows with, the same for every theme but the app's own", () => {
    const a = { id: "a", title: "Piranesi", authors: [], cover_url: null };
    const b = { id: "b", title: "Dune", authors: [], cover_url: null };
    const base = parseSpace({ theme: { backdrop: "cover" }, shows_books: true, top_books: [a, b] });
    expect(backdropBooks(base).map((x) => x.id)).toEqual(["a", "b"]);
    expect(backdropBooks({ ...base, theme_book: { ...b, note: null } }).map((x) => x.id)).toEqual(["b", "a"]);
    expect(backdropBooks({ ...base, top_books: [] })).toEqual([]);
    for (const backdrop of BACKDROPS)
      expect(backdropBooks({ ...base, theme: { ...base.theme, backdrop } }).map((x) => x.id), backdrop).toEqual(backdrop === "glow" ? [] : ["a", "b"]);
  });

  it("says whose cover glows and where, in the iPhone's words (ProfileSpaceRules)", () => {
    expect(coverGlowLine("Dune", true)).toBe("Your page and app glow with the colors of Dune.");
    expect(coverGlowLine("Dune", false)).toBe("Your page glows with the colors of Dune.");
    expect(coverGlowLine(null, true)).toBe("Pick a theme book or a Top 8 book and your page and app glow with its cover.");
    expect(coverGlowLine(null, false)).toBe("Pick a theme book or a Top 8 book and your page glows with its cover.");
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/ProfileSpace.swift"), "utf8");
    expect(swift).toContain(JSON.stringify(THEME_BOOK_HINT));
  });

  it("tidies a status line", () => {
    expect(cleanLine("  Reading   in \n the bath  ", 80)).toBe("Reading in the bath");
    expect(cleanLine("x".repeat(100), 80)).toHaveLength(80);
  });

  it("says how old a status is", () => {
    const now = new Date("2026-12-15T12:00:00Z");
    expect(statusAge({ set_at: "2026-12-15T09:00:00Z", pinned: false }, now)).toBe("Set today");
    expect(statusAge({ set_at: "2026-12-14T09:00:00Z", pinned: false }, now)).toBe("Set yesterday");
    expect(statusAge({ set_at: "2026-12-11T09:00:00Z", pinned: false }, now)).toBe("Set 4 days ago");
    expect(statusAge({ set_at: "2026-12-01T09:00:00Z", pinned: true }, now)).toBe("Pinned");
    expect(statusUntil("2026-12-15T12:00:00Z")).toBe("Shows until Dec 22");
  });

  it("times guestbook notes", () => {
    const now = new Date("2026-12-15T12:00:00Z");
    expect(noteTime("2026-12-15T11:59:40Z", now)).toBe("Just now");
    expect(noteTime("2026-12-15T11:40:00Z", now)).toBe("20 min ago");
    expect(noteTime("2026-12-15T07:00:00Z", now)).toBe("5 h ago");
    expect(noteTime("2026-12-10T07:00:00Z", now)).toBe("Dec 10");
  });

  it("explains a refused note", () => {
    expect(guestbookError("guestbook_rate_limit")).toMatch(/tomorrow/);
    expect(guestbookError('new row violates row-level security policy for table "guestbook_entries"')).toMatch(/Only friends/);
  });

  it("moves a book within the Top 8", () => {
    expect(moveBook(["a", "b", "c"], 2, 0)).toEqual(["c", "a", "b"]);
    expect(moveBook(["a", "b"], 0, 5)).toEqual(["a", "b"]);
  });
});

describe("addFavorite", () => {
  const book = (id: string): SpaceBook => ({ id, title: id, authors: [], cover_url: null });
  it("adds at the end, never twice and never a ninth", () => {
    const eight = Array.from({ length: 8 }, (_, i) => book(`b${i}`));
    expect(addFavorite([book("a")], book("b")).map((b) => b.id)).toEqual(["a", "b"]);
    expect(addFavorite([book("a")], book("a"))).toHaveLength(1);
    expect(addFavorite(eight, book("ninth"))).toBe(eight);
  });
});
