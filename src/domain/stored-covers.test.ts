import { describe, expect, it } from "vitest";
import { looksLikeJpeg, parseStoredCoverFile, storedCoverCopyUrl, storedCoverObject, storedCoverSrc } from "./stored-covers";

describe("storedCoverSrc", () => {
  it("serves Open Library covers from our copy, keeping the size", () => {
    expect(storedCoverSrc("https://covers.openlibrary.org/b/id/8231856-L.jpg")).toBe("/covers/ol/8231856-L.jpg");
    expect(storedCoverSrc("https://covers.openlibrary.org/b/id/8231856-M.jpg")).toBe("/covers/ol/8231856-M.jpg");
  });

  it("leaves every other address alone", () => {
    for (const url of [
      "https://covers.openlibrary.org/b/isbn/9780441013593-L.jpg",
      "https://covers.openlibrary.org/b/id/8231856.jpg",
      "https://assets.hardcover.app/edition/1/abc.jpg",
      "https://amgprbtvwavtianzmgpy.supabase.co/storage/v1/object/public/covers/u/b-1.jpg",
      "http://covers.openlibrary.org/b/id/8231856-L.jpg",
      "/covers/ol/8231856-L.jpg",
    ]) {
      expect(storedCoverSrc(url)).toBe(url);
    }
  });
});

describe("parseStoredCoverFile", () => {
  it("reads the id and size", () => {
    expect(parseStoredCoverFile("8231856-L.jpg")).toEqual({ id: 8231856, size: "L" });
    expect(parseStoredCoverFile("12-S.jpg")).toEqual({ id: 12, size: "S" });
  });

  it("rejects anything that isn't one of our cover files", () => {
    for (const file of ["8231856.jpg", "8231856-X.jpg", "0-L.jpg", "../1-L.jpg", "1-L.png", "1234567890123-L.jpg", "abc-L.jpg"]) {
      expect(parseStoredCoverFile(file)).toBeNull();
    }
  });

  it("names the bucket object", () => {
    expect(storedCoverObject(8231856, "M")).toBe("ol/8231856-M.jpg");
  });
});

describe("looksLikeJpeg", () => {
  it("knows a JPEG from Open Library's placeholder GIF", () => {
    expect(looksLikeJpeg(new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0]))).toBe(true);
    expect(looksLikeJpeg(new TextEncoder().encode("GIF89a"))).toBe(false);
    expect(looksLikeJpeg(new Uint8Array([]))).toBe(false);
  });
});

describe("storedCoverCopyUrl", () => {
  const supabase = "https://abc.supabase.co";
  it("points an Open Library cover at our bucket copy", () => {
    expect(storedCoverCopyUrl("https://covers.openlibrary.org/b/id/12345-L.jpg", supabase)).toBe(
      "https://abc.supabase.co/storage/v1/object/public/catalog-covers/ol/12345-L.jpg",
    );
    expect(storedCoverCopyUrl("https://covers.openlibrary.org/b/id/7-M.jpg", `${supabase}/`)).toBe(
      "https://abc.supabase.co/storage/v1/object/public/catalog-covers/ol/7-M.jpg",
    );
  });
  it("leaves other pictures alone", () => {
    expect(storedCoverCopyUrl("https://covers.openlibrary.org/b/olid/OL1M-L.jpg", supabase)).toBeNull();
    expect(storedCoverCopyUrl(`${supabase}/storage/v1/object/public/covers/me.jpg`, supabase)).toBeNull();
    expect(storedCoverCopyUrl("https://covers.openlibrary.org/b/id/12345-L.jpg", undefined)).toBeNull();
  });
});
