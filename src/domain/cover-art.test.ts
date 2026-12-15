import { describe, expect, it } from "vitest";
import { hardcoverCandidates, isBigger, originalArt, pictureDifference, sameShape } from "./cover-art";

describe("cover art", () => {
  it("keeps Open Library's original upload with its size", () => {
    expect(originalArt(15134395, { width: 660, height: 1000 })).toEqual({
      url: "https://covers.openlibrary.org/b/id/15134395.jpg",
      width: 660,
      height: 1000,
      source: "openlibrary",
    });
    expect(originalArt(1, { width: 0, height: 10 })).toBeNull();
    expect(originalArt(1, null)).toBeNull();
  });

  it("takes Hardcover images from its CDN, biggest first, skipping audiobook squares", () => {
    const got = hardcoverCandidates([
      { image: { url: "https://assets.hardcover.app/edition/1/a.jpg", width: 331, height: 500 } },
      { image: { url: "https://assets.hardcover.app/edition/2/b.jpg", width: 2400, height: 2400 } },
      { image: { url: "https://assets.hardcover.app/editions/3/c.jpg", width: 1600, height: 2560 } },
      { image: { url: "https://evil.example/x.jpg", width: 1600, height: 2560 } },
      { image: null },
    ]);
    expect(got.map((c) => c.url)).toEqual(["https://assets.hardcover.app/editions/3/c.jpg", "https://assets.hardcover.app/edition/1/a.jpg"]);
  });

  it("needs a real gain and the same shape", () => {
    expect(isBigger({ height: 2560 }, { height: 500 })).toBe(true);
    expect(isBigger({ height: 600 }, { height: 500 })).toBe(false);
    expect(sameShape({ width: 331, height: 500 }, { width: 1600, height: 2560 })).toBe(true);
    expect(sameShape({ width: 331, height: 500 }, { width: 2400, height: 2400 })).toBe(false);
  });

  it("measures how different two small pictures are", () => {
    expect(pictureDifference(new Uint8Array([10, 20, 30]), new Uint8Array([10, 20, 30]))).toBe(0);
    expect(pictureDifference(new Uint8Array([0, 0, 0]), new Uint8Array([255, 255, 255]))).toBe(1);
    expect(pictureDifference(new Uint8Array([0]), new Uint8Array([0, 0]))).toBe(1);
  });
});
