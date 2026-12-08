import { describe, expect, it } from "vitest";
import { formatInviteCode, isWellFormedInviteCode, normalizeInviteCode } from "./invites";
import { containsProfanity, displayText, maskProfanity } from "./moderation";
import { clampPercent, describeProgress, formatDuration, parseDuration, toPercent } from "./progress";
import { canSeeAnchor, effectivePosition, lockedMessage, replyAnchor } from "./spoilers";
import { usernameSchema } from "./usernames";

describe("progress", () => {
  it("converts pages, time and percent", () => {
    expect(toPercent({ kind: "page", page: 136, totalPages: 272 })).toBe(50);
    expect(toPercent({ kind: "time", positionSeconds: 9000, totalSeconds: 36000 })).toBe(25);
    expect(toPercent({ kind: "percent", percent: 33.333 })).toBe(33.33);
    expect(toPercent({ kind: "page", page: 400, totalPages: 272 })).toBe(100);
    expect(() => toPercent({ kind: "page", page: 1, totalPages: 0 })).toThrow();
  });

  it("clamps junk", () => {
    expect(clampPercent(Number.NaN)).toBe(0);
    expect(clampPercent(-5)).toBe(0);
  });

  it("parses and formats durations", () => {
    expect(parseDuration("1:02:03")).toBe(3723);
    expect(parseDuration("45:10")).toBe(2710);
    expect(parseDuration("3h 20m")).toBe(12000);
    expect(parseDuration("12:75")).toBeNull();
    expect(parseDuration("soon")).toBeNull();
    expect(formatDuration(12000)).toBe("3h 20m");
  });

  it("describes progress per format", () => {
    expect(describeProgress("audiobook", 42.7)).toBe("42% listened");
    expect(describeProgress("physical", 100)).toBe("Finished");
    expect(describeProgress(null, 0)).toBe("Not started");
  });
});

describe("spoilers", () => {
  it("mirrors the database gate", () => {
    expect(effectivePosition(null)).toBe(0);
    expect(canSeeAnchor(0, null)).toBe(true);
    expect(canSeeAnchor(60, { percent: 25, finished: false, spoilerShield: true })).toBe(false);
    expect(canSeeAnchor(60, { percent: 25, finished: false, spoilerShield: false })).toBe(true);
    expect(canSeeAnchor(60, { percent: 25, finished: true, spoilerShield: true })).toBe(true);
    expect(replyAnchor(0, 60)).toBe(60);
  });

  it("explains what's locked", () => {
    expect(lockedMessage(0, null)).toBeNull();
    expect(lockedMessage(3, 59.2)).toBe("3 comments further ahead, the next at 60%. Keep reading to unlock.");
  });
});

describe("moderation", () => {
  it("masks whole words only", () => {
    expect(maskProfanity("What the shit")).toBe("What the s•••");
    expect(maskProfanity("Scunthorpe and Dickens")).toBe("Scunthorpe and Dickens");
    expect(containsProfanity("bastard!")).toBe(true);
    expect(containsProfanity("lovely")).toBe(false);
    expect(displayText("shit", false)).toBe("shit");
  });
});

describe("invites and usernames", () => {
  it("normalises codes", () => {
    expect(normalizeInviteCode(" abcde-fgh23 ")).toBe("ABCDEFGH23");
    expect(isWellFormedInviteCode("abcde-fgh23")).toBe(true);
    expect(isWellFormedInviteCode("ABCDEFGHI0")).toBe(false);
    expect(formatInviteCode("ABCDEFGH23")).toBe("ABCDE-FGH23");
  });

  it("validates usernames", () => {
    expect(usernameSchema.parse(" Connor_A ")).toBe("connor_a");
    expect(usernameSchema.safeParse("no").success).toBe(false);
    expect(usernameSchema.safeParse("has space").success).toBe(false);
  });
});
