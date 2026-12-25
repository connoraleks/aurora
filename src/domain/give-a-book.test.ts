import { describe, expect, it } from "vitest";
import { canGive, giftChoices } from "./give-a-book";
import { AMAZON_DISCLOSURE, NO_REFERRALS, REFERRAL_DISCLOSURE } from "./referrals";

const BOOK = { title: "The Way of Kings", authors: ["Brandon Sanderson"], isbn13: "9780765326355" };
const amazon = { ...NO_REFERRALS, amazon: "bookworms-20" };

describe("canGive", () => {
  it("is for books they want to read, never comics", () => {
    expect(canGive({ status: "want_to_read", book: {} })).toBe(true);
    expect(canGive({ status: "want_to_read", book: { comic_kind: "manga" } })).toBe(false);
    for (const status of ["reading", "finished", "did_not_finish"]) expect(canGive({ status, book: {} })).toBe(false);
  });
});

describe("giftChoices", () => {
  it("offers a print book, an audiobook and an ebook, each saying where its gift option is", () => {
    const gift = giftChoices(BOOK, "Priya", { ids: NO_REFERRALS, surface: "web" });
    expect(gift.choices.map((c) => [c.kind, c.store])).toEqual([
      ["Print book", "Bookshop.org"],
      ["Audiobook", "Libro.fm"],
      ["Ebook", "Kindle"],
    ]);
    expect(gift.choices[2].detail).toBe("Choose “Buy for others” and enter Priya's email");
    expect(gift.choices.every((c) => c.url.startsWith("https://") && c.url.includes("The%20Way%20of%20Kings%20Brandon%20Sanderson"))).toBe(true);
    expect(gift.choices.some((c) => c.referral)).toBe(false);
    expect(gift.footnote).toBe("Priya isn't told you looked. You buy from the store.");
  });

  it("tags the stores we have codes for on the website, and says so", () => {
    const gift = giftChoices(BOOK, "Priya", { ids: amazon, surface: "web" });
    expect(gift.choices.map((c) => c.referral)).toEqual([false, false, true]);
    expect(gift.choices[2].url).toContain("tag=bookworms-20");
    expect(gift.footnote).toContain(REFERRAL_DISCLOSURE);
    expect(gift.footnote).toContain(AMAZON_DISCLOSURE);
  });

  it("keeps Amazon plain in the iPhone app until Amazon approves it", () => {
    const app = giftChoices(BOOK, "Priya", { ids: { ...amazon, libroFmAwin: "123456" }, surface: "app_us" });
    expect(app.choices.map((c) => c.referral)).toEqual([false, true, false]);
    expect(app.choices[2].url).not.toContain("tag=");
    expect(app.footnote).toContain(REFERRAL_DISCLOSURE);
    expect(app.footnote).not.toContain(AMAZON_DISCLOSURE);
  });
});
