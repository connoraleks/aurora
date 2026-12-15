import { describe, expect, it } from "vitest";
import { buildIcs, formatMeetingTime, icsEscape, icsFold, utcToZonedLocal, zonedLocalToUtc } from "./meetings";

describe("meeting times", () => {
  it("converts wall-clock time in a zone to UTC, across DST", () => {
    expect(zonedLocalToUtc("2026-12-15T19:30", "America/New_York")?.toISOString()).toBe("2026-12-16T00:30:00.000Z");
    expect(zonedLocalToUtc("2026-07-15T19:30", "America/New_York")?.toISOString()).toBe("2026-07-15T23:30:00.000Z");
    expect(zonedLocalToUtc("2026-07-15T19:30", "Asia/Kolkata")?.toISOString()).toBe("2026-07-15T14:00:00.000Z");
    expect(zonedLocalToUtc("2026-07-15 19:30", "UTC")).toBeNull();
    expect(zonedLocalToUtc("2026-07-15T19:30", "Mars/Olympus")).toBeNull();
  });

  it("round-trips for editing", () => {
    expect(utcToZonedLocal("2026-12-16T00:30:00.000Z", "America/New_York")).toBe("2026-12-15T19:30");
    expect(utcToZonedLocal("2026-07-15T14:00:00Z", "Asia/Kolkata")).toBe("2026-07-15T19:30");
  });
});

describe("formatMeetingTime", () => {
  it("never throws on a bad time or zone", () => {
    expect(formatMeetingTime("infinity", "UTC")).toBe("Time to be confirmed");
    expect(formatMeetingTime("2026-03-01T18:00:00Z", "Not/AZone")).toMatch(/UTC/);
    expect(formatMeetingTime("2026-03-01T18:00:00Z", "America/New_York")).toMatch(/1:00/);
  });
});

describe("ics", () => {
  it("escapes and folds", () => {
    expect(icsEscape("a,b;c\\d\ne")).toBe("a\\,b\\;c\\\\d\\ne");
    const folded = icsFold("DESCRIPTION:" + "é".repeat(60));
    for (const line of folded.split("\r\n")) expect(new TextEncoder().encode(line).length).toBeLessThanOrEqual(75);
    expect(folded.split("\r\n").slice(1).every((l) => l.startsWith(" "))).toBe(true);
  });

  it("builds a calendar event in UTC with a default length", () => {
    const ics = buildIcs(
      {
        id: "m1",
        title: "Piranesi wrap-up",
        startsAt: "2026-12-16T00:30:00Z",
        endsAt: null,
        location: "Olive's place, 2nd floor",
        videoUrl: null,
        notes: null,
        clubName: "Tuesday Readers",
        url: "https://example.test/clubs/c/meetings/m1",
        updatedAt: "2026-12-09T00:00:00Z",
      },
      new Date("2026-12-09T12:00:00Z"),
    );
    expect(ics).toContain("DTSTART:20261216T003000Z\r\n");
    expect(ics).toContain("DTEND:20261216T020000Z\r\n");
    expect(ics).toContain("LOCATION:Olive's place\\, 2nd floor\r\n");
    expect(ics).toContain("UID:meeting-m1@aurora");
    expect(ics.endsWith("END:VCALENDAR\r\n")).toBe(true);
  });
});
