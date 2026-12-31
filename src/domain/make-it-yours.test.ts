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

const iphone = readFileSync("ios/Aurora/MakeItYours/MakeItYours.swift", "utf8");
const android = readFileSync("android/rules/src/main/kotlin/live/bookworms/rules/MakeItYoursStep.kt", "utf8");

it("opens with the same words on the iPhone and Android", () => {
  for (const app of [iphone, android]) expect(app).toContain(`"${MAKE_IT_YOURS_INTRO}"`);
});

it("has the same steps on Android as on the iPhone, but for the app icon and the widgets", () => {
  const said = [...iphone.matchAll(/case \.(\w+): "(.+)"/g)].filter(([, step]) => step !== "icon" && step !== "widgets");
  expect(said).toHaveLength(12);
  const steps = said.slice(0, 6).map(([, step, title], i) => `${step[0].toUpperCase()}${step.slice(1)}("${title}", "${said[i + 6][2]}")`);
  expect([...android.matchAll(/^ {4}(\w+\(".+"\))[,;]$/gm)].map((line) => line[1])).toEqual(steps);
});
