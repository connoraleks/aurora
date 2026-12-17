import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  NO_SUPERLATIVES,
  SUPERLATIVE_DAYS,
  SUPERLATIVE_KEYS,
  SUPERLATIVE_MEMBERS,
  SUPERLATIVE_TITLES,
  holderNames,
  parseClubSuperlatives,
  superlativeReason,
  superlativesNote,
} from "./club-superlatives";

describe("club superlatives", () => {
  it("reads what the database answers", () => {
    const state = parseClubSuperlatives({
      enabled: true,
      can_edit: true,
      members: 4,
      since: "2026-09-18",
      titles: [
        { key: "tastemaker", amount: 1, holders: ["c"] },
        { key: "talker", amount: 12, holders: ["a", "b"] },
      ],
    });
    expect(state).toEqual({
      enabled: true,
      canEdit: true,
      members: 4,
      titles: [
        { key: "talker", amount: 12, holders: ["a", "b"] },
        { key: "tastemaker", amount: 1, holders: ["c"] },
      ],
    });
  });

  it("leaves out what it doesn't know and never fails", () => {
    expect(parseClubSuperlatives(null)).toEqual(NO_SUPERLATIVES);
    expect(parseClubSuperlatives("nope")).toEqual(NO_SUPERLATIVES);
    const state = parseClubSuperlatives({
      enabled: true,
      members: "x",
      titles: [
        { key: "slowest", amount: 3, holders: ["a"] },
        { key: "talker", amount: 0, holders: ["a"] },
        { key: "regular", amount: 2, holders: [] },
        { key: "finisher", amount: 2, holders: ["a", "b", "c"] },
        { key: "finisher", amount: 9, holders: ["z"] },
        null,
      ],
    });
    expect(state.members).toBe(0);
    expect(state.canEdit).toBe(false);
    expect(state.titles).toEqual([{ key: "finisher", amount: 2, holders: ["a", "b"] }]);
  });

  it("says why someone holds a title", () => {
    const reason = (key: (typeof SUPERLATIVE_KEYS)[number], amount: number, holders = ["a"]) => superlativeReason({ key, amount, holders });
    expect(reason("talker", 12)).toBe("12 comments");
    expect(reason("talker", 12, ["a", "b"])).toBe("12 comments each");
    expect(reason("regular", 3)).toBe("Going to 3 meetings");
    expect(reason("finisher", 2)).toBe("Finished 2 club books");
    expect(reason("page_turner", 1240)).toBe("Read 1,240 pages");
    expect(reason("tastemaker", 1)).toBe("1 pick the club voted in");
    expect(reason("tastemaker", 2, ["a", "b"])).toBe("2 picks the club voted in each");
  });

  it("names one holder or two", () => {
    expect(holderNames(["Ana"])).toBe("Ana");
    expect(holderNames(["Ana", "Ben"])).toBe("Ana and Ben");
    expect(holderNames([])).toBe("");
  });

  it("says something kind when there are no titles", () => {
    expect(superlativesNote({ ...NO_SUPERLATIVES, enabled: true, members: 2 })).toBe("Titles start once the club has 3 members.");
    expect(superlativesNote({ ...NO_SUPERLATIVES, enabled: true, members: 5 })).toBe("No titles yet. They show up as the club talks, meets and reads.");
    expect(superlativesNote({ ...NO_SUPERLATIVES, enabled: true, members: 5, titles: [{ key: "talker", amount: 4, holders: ["a"] }] })).toBeNull();
  });

  it("has no title for doing least", () => {
    for (const key of SUPERLATIVE_KEYS) expect(SUPERLATIVE_TITLES[key]).not.toMatch(/least|last|slow|quiet/i);
  });

  it("matches the database and the iPhone app", () => {
    const sql = readFileSync(join(process.cwd(), "supabase/migrations/20270222000100_club_superlatives.sql"), "utf8");
    for (const key of SUPERLATIVE_KEYS) expect(sql).toContain(`'${key}'`);
    expect(sql).toContain(`interval '${SUPERLATIVE_DAYS} days'`);
    expect(sql).toContain(`cardinality(v_members) < ${SUPERLATIVE_MEMBERS}`);
    const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/ClubSuperlatives.swift"), "utf8");
    expect(swift).toContain(`static let days = ${SUPERLATIVE_DAYS}`);
    expect(swift).toContain(`static let membersNeeded = ${SUPERLATIVE_MEMBERS}`);
    expect(swift).toContain('case talker, regular, finisher, pageTurner = "page_turner", tastemaker');
    for (const key of SUPERLATIVE_KEYS) expect(swift).toContain(`"${SUPERLATIVE_TITLES[key]}"`);
  });
});
