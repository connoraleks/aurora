import { describe, expect, it } from "vitest";
import { MARK_NOTE_MAX, cleanMarkNote, markColor, markShareText, marksSummary, nextChangeTime } from "./marks";

describe("highlights on a book page", () => {
  it("draws a highlight in its own color, or yellow when it has none we know", () => {
    expect(markColor("pink")).toBe("pink");
    expect(markColor("theme")).toBe("theme");
    expect(markColor(null)).toBe("yellow");
    expect(markColor("teal")).toBe("yellow");
  });

  it("tidies a note and keeps it to the limit", () => {
    expect(cleanMarkNote("  the House\r\nagain  ")).toBe("the House\nagain");
    expect(cleanMarkNote("   \n ")).toBeNull();
    expect(Array.from(cleanMarkNote("x".repeat(MARK_NOTE_MAX + 50)) ?? "")).toHaveLength(MARK_NOTE_MAX);
  });

  it("sums the row up", () => {
    expect(marksSummary([{ note: null }, { note: null }])).toBe("2");
    expect(marksSummary([{ note: "one" }, { note: null }])).toBe("2 · 1 note");
    expect(marksSummary([{ note: "one" }, { note: "two" }, { note: null }])).toBe("3 · 2 notes");
  });

  it("words a highlight for pasting", () => {
    expect(markShareText({ excerpt: "The Beauty of the House is immeasurable", note: null }, "Piranesi", ["Susanna Clarke"])).toBe(
      "“The Beauty of the House is immeasurable”\nPiranesi, Susanna Clarke",
    );
    expect(markShareText({ excerpt: "A line", note: "Mine" }, "Untitled", [])).toBe("“A line”\nMine\nUntitled");
  });

  it("stamps a change after the one it replaces, even past a clock that runs ahead", () => {
    const now = new Date("2026-12-19T12:00:00.000Z");
    expect(nextChangeTime("2026-12-18T09:00:00Z", now)).toBe("2026-12-19T12:00:00.000Z");
    expect(nextChangeTime(null, now)).toBe("2026-12-19T12:00:00.000Z");
    expect(nextChangeTime("2026-12-19T13:00:00.000Z", now)).toBe("2026-12-19T13:00:00.001Z");
    expect(nextChangeTime("2026-12-19T12:00:00.000Z", now)).toBe("2026-12-19T12:00:00.001Z");
  });
});
