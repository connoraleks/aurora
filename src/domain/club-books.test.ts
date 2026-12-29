import { describe, expect, it } from "vitest";
import { finishedCount, startBookQuestion, startedLine, startsWhen, winnerRow } from "./club-books";

it("names the book that ends when the next one starts", () => {
  expect(startBookQuestion("The Salt Road", "The Lantern Keeper")).toEqual({
    question: "Start The Salt Road now?",
    detail: "The Lantern Keeper moves to the club's finished books. Its discussion stays open, and everyone keeps their own place.",
  });
  expect(startBookQuestion("The Salt Road", null)).toEqual({ question: "Start The Salt Road now?", detail: undefined });
});

it("says how many have finished the book being read", () => {
  expect(finishedCount(3, 5)).toBe("3 of 5 have finished it");
  expect(finishedCount(1, 5)).toBe("1 of 5 has finished it");
  expect(finishedCount(0, 5)).toBe("Nobody has finished it yet");
  expect(finishedCount(5, 5)).toBe("Everyone has finished it");
  expect(finishedCount(1, 1)).toBe("You've finished it");
});

it("tells members what the winner is waiting for", () => {
  expect(startsWhen("The Lantern Keeper", finishedCount(3, 5))).toBe("An admin starts it when the club is done with The Lantern Keeper. 3 of 5 have finished it.");
  expect(startsWhen(null, "")).toBe("An admin starts it when the club is ready.");
});

it("shows the winner on the club's page while it waits", () => {
  const book = { title: "The Salt Road", nominations: 3, current: "The Lantern Keeper" };
  expect(winnerRow({ ...book, isAdmin: true })).toEqual({ title: "The Salt Road won the vote", detail: "Up next, when you're ready" });
  expect(winnerRow({ ...book, isAdmin: false })).toEqual({ title: "The Salt Road won the vote", detail: "Up next, after The Lantern Keeper" });
  expect(winnerRow({ ...book, nominations: 1, isAdmin: false, current: null })).toEqual({ title: "The Salt Road is next", detail: "Up next" });
});

describe("a winner the club has started", () => {
  const at = { today: "2026-12-29", timeZone: "America/New_York" };
  it("says since when, and by when", () => {
    expect(startedLine({ ...at, startedAt: "2026-12-29T17:00:00Z", finishBy: "2027-01-31" })).toBe("Started today. Finish by January 31.");
    // Evening on the 27th in New York is the 28th in UTC.
    expect(startedLine({ ...at, startedAt: "2026-12-28T02:00:00Z", finishBy: null })).toBe("Started December 27.");
    expect(startedLine({ ...at, startedAt: null, finishBy: null })).toBe("");
  });
});
