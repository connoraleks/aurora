import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  DEFAULT_HOME,
  HOME_CARDS,
  HOME_CARD_HINTS,
  HOME_CARD_LABELS,
  homeLead,
  homeRows,
  homeStripCount,
  homeToStore,
  isUsualHomeOrder,
  resolveHome,
  shownHomeCards,
} from "./home-arrangement";

// The same cases as ios/AuroraTests/HomeArrangementTests.swift.
describe("arrange Home", () => {
  it("is the usual Home until it's arranged", () => {
    expect(resolveHome([], [])).toEqual(DEFAULT_HOME);
    expect(resolveHome(null, undefined)).toEqual(DEFAULT_HOME);
    expect(DEFAULT_HOME.order).toEqual(["current", "league", "friends", "week", "also", "clubs", "next"]);
    expect(homeToStore(DEFAULT_HOME)).toEqual({ order: [], hidden: [] });
  });

  it("keeps the reader's order, dropping what it doesn't know and anything named twice", () => {
    const home = resolveHome(["clubs", "shop", "current", "clubs", "week", "also", "next", "friends", "league"], ["also", "also", "nope"]);
    expect(home.order).toEqual(["clubs", "current", "week", "also", "next", "friends", "league"]);
    expect(home.hidden).toEqual(["also"]);
    expect(isUsualHomeOrder(home)).toBe(false);
    expect(shownHomeCards(home)).toEqual(["clubs", "current", "week", "next", "friends", "league"]);
    expect(homeToStore(home)).toEqual({ order: home.order, hidden: ["also"] });
  });

  it("puts a card that was never placed after the card it usually follows", () => {
    // An arrangement saved before "also" and "league" existed.
    expect(resolveHome(["clubs", "week", "current", "next", "friends"], []).order).toEqual([
      "clubs",
      "week",
      "also",
      "current",
      "league",
      "next",
      "friends",
    ]);
    expect(resolveHome(["next", "week"], []).order).toEqual(["next", "week", "also", "clubs", "current", "league", "friends"]);
  });

  it("stores nothing for the usual order, but still the hidden cards", () => {
    const home = resolveHome([], ["league", "next"]);
    expect(isUsualHomeOrder(home)).toBe(true);
    expect(homeToStore(home)).toEqual({ order: [], hidden: ["league", "next"] });
    // Hidden cards are stored in the order they stand on Home.
    expect(homeToStore({ order: [...HOME_CARDS], hidden: ["next", "league"] }).hidden).toEqual(["league", "next"]);
  });

  it("counts the short strips that open Home", () => {
    expect(homeStripCount(["league", "friends", "current", "week"])).toBe(2);
    expect(homeStripCount(["friends", "current", "league"])).toBe(1);
    expect(homeStripCount(["current", "friends"])).toBe(0);
    expect(homeStripCount(["friends"])).toBe(1);
    expect(homeStripCount([])).toBe(0);
  });

  it("puts the book first, with the news, strips and the card beside it around it", () => {
    expect(homeLead(["current", "league", "friends", "week", "also", "clubs", "next"])).toEqual({
      strips: ["league", "friends"],
      side: "week",
      rest: ["also", "clubs", "next"],
    });
    expect(homeLead(["current", "friends", "also", "next"])).toEqual({ strips: ["friends"], side: "also", rest: ["next"] });
    // A full-width card can't sit beside the book.
    expect(homeLead(["current", "next", "week"])).toEqual({ strips: [], side: null, rest: ["next", "week"] });
    expect(homeLead(["current"])).toEqual({ strips: [], side: null, rest: [] });
    // Another card first: Home keeps the news on top.
    expect(homeLead(["friends", "current", "week"])).toBeNull();
    expect(homeLead(["week", "current"])).toBeNull();
    expect(homeLead([])).toBeNull();
  });

  it("pairs cards up in rows, with full-width cards and odd ones out on their own", () => {
    expect(homeRows(["current", "week", "also", "clubs", "next"])).toEqual([["current", "week"], ["also", "clubs"], ["next"]]);
    expect(homeRows(["current", "also", "clubs", "next"])).toEqual([["current", "also"], ["clubs"], ["next"]]);
    expect(homeRows(["clubs", "next", "current", "week", "friends", "also"])).toEqual([
      ["clubs"],
      ["next"],
      ["current", "week"],
      ["friends"],
      ["also"],
    ]);
    expect(homeRows([])).toEqual([]);
  });

  it("matches the iPhone app and the database", () => {
    const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/HomeArrangement.swift"), "utf8");
    expect(swift).toContain(`case ${HOME_CARDS.join(", ")}\n`);
    for (const card of HOME_CARDS) {
      expect(swift).toContain(`case .${card}: "${HOME_CARD_LABELS[card]}"`);
      expect(swift).toContain(`case .${card}: "${HOME_CARD_HINTS[card]}"`);
    }
    expect(swift).toContain("var isWide: Bool { self == .league || self == .friends || self == .next }");
    expect(swift).toContain("var isStrip: Bool { self == .league || self == .friends }");
    const sql = readFileSync(join(process.cwd(), "supabase/migrations/20270218000100_arrange_home.sql"), "utf8");
    // The database only checks which cards are named, so its list keeps the order it was written in.
    const named = ["league", "friends", "current", "week", "also", "clubs", "next"];
    expect([...HOME_CARDS].sort()).toEqual([...named].sort());
    const list = `array[${named.map((k) => `'${k}'`).join(", ")}]::text[]`;
    expect(sql.split(list).length - 1).toBe(2);
    expect(sql).toContain(`cardinality(home_order) <= ${HOME_CARDS.length}`);
  });
});
