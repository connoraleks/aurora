import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { INK_COLORS } from "./bookplate";
import { CLUB_COLOR_WORDS, CLUB_MOTTO_INK, CLUB_MOTTO_MAX, NO_CLUB_LOOK, cleanMotto, clubColor, clubInk, clubLookToStore, emblemLabel, hasClubLook, parseClubLook, sampleEmblem } from "./club-look";

describe("a club's motto", () => {
  it("is one trimmed line", () => {
    expect(cleanMotto("  One more\n chapter  ")).toBe("One more chapter");
    expect(cleanMotto("\t\n ")).toBe("");
  });

  it("holds 60 characters, counted as the database counts them", () => {
    expect(cleanMotto("x".repeat(80))).toHaveLength(CLUB_MOTTO_MAX);
    // An emoji is one character to the database and two to JavaScript.
    const hearts = "📚".repeat(70);
    expect(Array.from(cleanMotto(hearts))).toHaveLength(CLUB_MOTTO_MAX);
    // Cut at a space leaves no space at the end.
    expect(cleanMotto(`${"x".repeat(59)} tail`)).toBe("x".repeat(59));
  });
});

describe("a club's look", () => {
  it("reads what is stored and drops what this app can't draw", () => {
    expect(parseClubLook(null)).toEqual(NO_CLUB_LOOK);
    expect(parseClubLook({ emblem: null, motto: null })).toEqual(NO_CLUB_LOOK);
    expect(parseClubLook({ emblem: { frame: "seal", ink: "forest", motif: "worm", initials: "TR" }, motto: "One more chapter", color: "#1F3A68" })).toEqual({
      emblem: { frame: "seal", ink: "forest", motif: "worm", initials: "TR" },
      motto: "One more chapter",
      color: "#1f3a68",
    });
    expect(parseClubLook({ emblem: { frame: "star", ink: "forest", motif: "worm" }, motto: 12, color: "red" })).toEqual(NO_CLUB_LOOK);
  });

  it("stores nulls for what the club doesn't have", () => {
    expect(clubLookToStore(NO_CLUB_LOOK)).toEqual({ emblem: null, motto: null, color: null });
    expect(clubLookToStore({ emblem: { frame: "round", ink: "navy", motif: "moon", initials: "" }, motto: "  Slow readers  ", color: "#C1FFFE" })).toEqual({
      emblem: { frame: "round", ink: "navy", motif: "moon" },
      motto: "Slow readers",
      color: "#c1fffe",
    });
  });

  it("knows when there is one", () => {
    expect(hasClubLook(NO_CLUB_LOOK)).toBe(false);
    expect(hasClubLook(undefined)).toBe(false);
    expect(hasClubLook({ ...NO_CLUB_LOOK, motto: "Hi" })).toBe(true);
    expect(hasClubLook({ ...NO_CLUB_LOOK, emblem: sampleEmblem("Tuesday Readers") })).toBe(true);
  });

  it("prints in the emblem's ink, whatever color the club picked", () => {
    const look = { emblem: { frame: "round", ink: "plum", motif: "cat", initials: "" }, motto: "Hi", color: "#c1fffe" } as const;
    expect(clubInk(look)).toBe("plum");
    expect(clubInk({ ...look, emblem: null })).toBe(CLUB_MOTTO_INK);
  });

  it("has the color it picked, else the emblem's, else none", () => {
    const look = { emblem: { frame: "round", ink: "plum", motif: "cat", initials: "" }, motto: "Hi", color: "#c1fffe" } as const;
    expect(clubColor(look)).toBe("#c1fffe");
    expect(clubColor({ ...look, emblem: null })).toBe("#c1fffe");
    expect(clubColor({ ...look, color: null })).toBe(INK_COLORS.plum);
    expect(clubColor({ ...NO_CLUB_LOOK, motto: "Hi" })).toBeNull();
  });

  it("starts a new emblem from the club's initials", () => {
    expect(sampleEmblem("Tuesday Readers")).toEqual({ frame: "round", ink: "oxblood", motif: "book", initials: "TR" });
    expect(sampleEmblem("  ").initials).toBe("");
  });

  it("is read out as the club's emblem", () => {
    expect(emblemLabel({ frame: "seal", ink: "forest", motif: "worm", initials: "TR" }, "Tuesday Readers")).toBe("Tuesday Readers' emblem: bookworm, initials T R");
    expect(emblemLabel({ frame: "seal", ink: "forest", motif: "moon", initials: "" }, "Night Owl Club")).toBe("Night Owl Club's emblem: moon");
    expect(emblemLabel({ frame: "seal", ink: "forest", motif: null, initials: "AB" })).toBe("Club emblem: initials A B");
  });
});

describe("the same rules everywhere", () => {
  it.each(Object.values(CLUB_COLOR_WORDS))("says it the same on the iPhone: %s", (words) => {
    expect(readFileSync(join(process.cwd(), "ios/Aurora/Domain/ClubLook.swift"), "utf8")).toContain(`"${words}"`);
  });

  it("has the motto's length in the migration and the iPhone app", () => {
    const sql = readFileSync(join(process.cwd(), "supabase/migrations/20270219000100_club_look.sql"), "utf8");
    expect(sql).toContain(`char_length(motto) between 1 and ${CLUB_MOTTO_MAX}`);
    const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/ClubLook.swift"), "utf8");
    expect(swift).toContain(`static let mottoMax = ${CLUB_MOTTO_MAX}`);
    expect(swift).toContain(`static let mottoInk = Bookplate.Ink.${CLUB_MOTTO_INK}`);
  });
});
