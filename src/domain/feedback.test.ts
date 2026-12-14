import { describe, expect, it } from "vitest";
import { describeBrowser, feedbackSchema } from "./feedback";

describe("feedback", () => {
  it("needs some words and caps the length", () => {
    expect(feedbackSchema.safeParse({ body: "   " }).success).toBe(false);
    expect(feedbackSchema.safeParse({ body: "x".repeat(2001) }).success).toBe(false);
    expect(feedbackSchema.parse({ body: "  The log sheet is cut off  " }).body).toBe("The log sheet is cut off");
  });

  it("names the browser without anything personal", () => {
    expect(
      describeBrowser(
        "Mozilla/5.0 (iPhone; CPU iPhone OS 27_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.1 Mobile/15E148 Safari/604.1",
      ),
    ).toBe("Safari on iOS, mobile");
    expect(
      describeBrowser("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0 Safari/537.36 Vivaldi/7.5"),
    ).toBe("Vivaldi on Windows");
    expect(describeBrowser(null)).toBeNull();
  });
});
