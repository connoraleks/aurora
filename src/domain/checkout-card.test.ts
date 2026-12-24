import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { CHECKOUT_CARD, CHECKOUT_LINES, checkoutCardData, checkoutCount, checkoutHolder, checkoutNumber, stampDate } from "./checkout-card";

const reader = { name: "Sam", username: "sam", books: 55 };
const row = (title: string, over: Partial<Parameters<typeof checkoutCardData>[0][number]> = {}) => ({ title, finishedOn: "2026-12-21", rating: 9, isIssue: false, ...over });

describe("the checkout card", () => {
  it("lists dated finishes and leaves out private books and comic issues", () => {
    const card = checkoutCardData([row("Emma"), row("Secret", { hidden: true }), row("Saga #1", { isIssue: true }), row("Undated", { finishedOn: null }), row("Dune", { rating: null })], reader)!;
    expect(card.entries.map((e) => [e.title, e.rating])).toEqual([["Emma", 9], ["Dune", null]]);
    expect(checkoutCardData([row("Secret", { hidden: true })], reader)).toBeNull();
  });

  it("holds as many as the tall card has lines, and never counts fewer than it lists", () => {
    const card = checkoutCardData(Array.from({ length: 20 }, (_, i) => row(`Book ${i}`)), { ...reader, books: 0 })!;
    expect(card.entries).toHaveLength(CHECKOUT_LINES.tall);
    expect(card.books).toBe(CHECKOUT_LINES.tall);
  });

  it("stamps the day, with the year once it's an earlier one", () => {
    expect(stampDate("2026-12-07", "2026-12-21")).toBe("DEC 07");
    expect(stampDate("2025-01-30", "2026-12-21")).toBe("JAN 30 '25");
  });

  it("numbers and counts", () => {
    expect(checkoutNumber(55)).toBe("No. 0055");
    expect(checkoutNumber(12345)).toBe("No. 12345");
    expect(checkoutCount(1)).toBe("1 book on this card");
    expect(checkoutCount(1234)).toBe("1,234 books on this card");
  });

  it("names its reader only while they want it to", () => {
    expect(checkoutHolder(reader, true)).toBe("Sam");
    expect(checkoutHolder(reader, false)).not.toContain("Sam");
  });

  it("is worded the same in the iPhone app", () => {
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/CheckoutCard.swift"), "utf8");
    for (const line of Object.values(CHECKOUT_CARD)) expect(swift).toContain(`"${line}"`);
  });
});
