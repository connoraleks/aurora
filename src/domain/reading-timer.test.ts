import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { TIMER_WORDS, minutesText, parseMinutes, timerClock, timerElapsedSeconds, timerLogFill, timerMinutes, TIMER_LONG_MINUTES } from "./reading-timer";

describe("reading timer", () => {
  const started = "2026-12-19T20:00:00Z";

  it("counts from the start, less time paused, stopping at a pause", () => {
    const running = { userBookId: "a", startedAt: started, pausedAt: null, pausedSeconds: 120 };
    expect(timerElapsedSeconds(running, Date.parse("2026-12-19T20:30:00Z"))).toBe(28 * 60);
    const paused = { ...running, pausedAt: "2026-12-19T20:10:00Z" };
    expect(timerElapsedSeconds(paused, Date.parse("2026-12-19T23:00:00Z"))).toBe(8 * 60);
    // A clock behind the server never shows less than nothing.
    expect(timerElapsedSeconds(running, Date.parse("2026-12-19T19:59:00Z"))).toBe(0);
  });

  it("rounds to whole minutes, under half a minute is none, at most a day", () => {
    expect(timerMinutes(20)).toBeNull();
    expect(timerMinutes(30)).toBe(1);
    expect(timerMinutes(25 * 60 + 29)).toBe(25);
    expect(timerMinutes(25 * 60 + 30)).toBe(26);
    expect(timerMinutes(3 * 86_400)).toBe(1440);
  });

  it("fills in a sitting's time, but asks when the timer was probably left on", () => {
    expect(timerLogFill(null).minutes).toBeNull();
    expect(timerLogFill(45)).toEqual({ minutes: 45, note: "Saving ends the timer. Change the time if you stepped away." });
    expect(timerLogFill(TIMER_LONG_MINUTES).minutes).toBe(240);
    const overnight = timerLogFill(555);
    expect(overnight.minutes).toBeNull();
    expect(overnight.note).toContain("Your timer ran for 9 hr 15 min,");
    expect(timerLogFill(1440).note).toContain("ran for a day or more,");
  });

  it("shows the clock and the time read", () => {
    expect(timerClock(0)).toBe("0:00");
    expect(timerClock(247)).toBe("4:07");
    expect(timerClock(3723)).toBe("1:02:03");
    expect(minutesText(25)).toBe("25 min");
    expect(minutesText(60)).toBe("1 hr");
    expect(minutesText(65)).toBe("1 hr 5 min");
  });

  it("reads a typed time", () => {
    expect(parseMinutes("25")).toBe(25);
    expect(parseMinutes(" 25 min ")).toBe(25);
    expect(parseMinutes("1:05")).toBe(65);
    expect(parseMinutes("1h 5m")).toBe(65);
    expect(parseMinutes("2h")).toBe(120);
    expect(parseMinutes("0")).toBeNull();
    expect(parseMinutes("1:75")).toBeNull();
    expect(parseMinutes("2000")).toBeNull();
    expect(parseMinutes("soon")).toBeNull();
  });

  it("uses the same words and limits as the iPhone app", () => {
    const swift = readFileSync("ios/Aurora/Domain/ReadingTimer.swift", "utf8");
    for (const word of Object.values(TIMER_WORDS)) expect(swift, word).toContain(`"${word}"`);
    expect(swift).toContain("maxMinutes = 1440");
    expect(swift).toContain(`longMinutes = ${TIMER_LONG_MINUTES}`);
    expect(swift).toContain(timerLogFill(45).note);
    for (const part of timerLogFill(555).note.split("9 hr 15 min")) expect(swift).toContain(part);
  });
});
