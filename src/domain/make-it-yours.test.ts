import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { MAKE_IT_YOURS_INTRO, makeItYoursState } from "./make-it-yours";

describe("makeItYoursState", () => {
  it("is due until the account says it was opened", () => {
    expect(makeItYoursState({ data: null, error: null })).toBe("due");
    expect(makeItYoursState({ data: { make_it_yours_seen_at: null }, error: null })).toBe("due");
    expect(makeItYoursState({ data: { make_it_yours_seen_at: "2026-12-25T05:00:00Z" }, error: null })).toBe("seen");
  });
  it("never opens on a guess: a failed read (or a column that isn't live yet) waits", () => {
    expect(makeItYoursState({ data: null, error: { message: "column does not exist" } })).toBe("unknown");
  });
});

it("opens with the same words on the iPhone", () => {
  expect(readFileSync("ios/Aurora/MakeItYours/MakeItYours.swift", "utf8")).toContain(`"${MAKE_IT_YOURS_INTRO}"`);
});
