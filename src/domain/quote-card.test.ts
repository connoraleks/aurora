import { describe, expect, it } from "vitest";
import { quoteCardCapacity, quoteCardCoverAllowed, quoteCardCoverNext, quoteCardFileName, quoteCardFit, quoteCardProblem } from "./quote-card";

const sentence = "Nothing is so painful to the human mind as a great and sudden change. ";

describe("quoteCardFit", () => {
  it("gives a short line the largest type", () => {
    expect(quoteCardFit("Beware; for I am fearless, and therefore powerful.", "square")?.fontSize).toBe(76);
  });

  it("shrinks the type as the passage grows", () => {
    const short = quoteCardFit(sentence.repeat(2).trim(), "square")!;
    const long = quoteCardFit(sentence.repeat(8).trim(), "square")!;
    expect(long.fontSize).toBeLessThan(short.fontSize);
  });

  it("stops at a floor: a passage that is too long doesn't fit at all", () => {
    expect(quoteCardFit(sentence.repeat(14).trim(), "square")).toBeNull();
  });

  it("holds more on the tall card", () => {
    const body = sentence.repeat(14).trim();
    expect(body.length).toBeLessThanOrEqual(1000);
    expect(quoteCardFit(body, "tall")).not.toBeNull();
    expect(quoteCardCapacity("tall")).toBeGreaterThan(quoteCardCapacity("square"));
  });

  it("counts each paragraph's own lines", () => {
    const oneBlock = quoteCardFit("a".repeat(120), "square")!;
    const manyLines = quoteCardFit(Array(12).fill("Short line.").join("\n"), "square")!;
    expect(manyLines.fontSize).toBeLessThan(oneBlock.fontSize);
  });

  it("fits anything a quote can hold on the tall card", () => {
    expect(quoteCardFit(sentence.repeat(15).slice(0, 1000), "tall")).not.toBeNull();
  });
});

describe("quoteCardProblem", () => {
  it("is quiet when the passage fits", () => {
    expect(quoteCardProblem("Beware.", "square")).toBeNull();
  });

  it("suggests the tall card when only the square is too small", () => {
    expect(quoteCardProblem(sentence.repeat(14).trim(), "square")).toMatch(/Try the tall one/);
  });

  it("asks for a passage", () => {
    expect(quoteCardProblem("  ", "tall")).toMatch(/no passage/);
  });
});

describe("covers and file names", () => {
  it("only fetches covers from the catalogs", () => {
    expect(quoteCardCoverAllowed("https://covers.openlibrary.org/b/id/123-L.jpg")).toBe(true);
    expect(quoteCardCoverAllowed("https://books.google.com/books/content?id=x")).toBe(true);
    expect(quoteCardCoverAllowed("https://lh3.googleusercontent.com/x")).toBe(true);
    expect(quoteCardCoverAllowed("http://covers.openlibrary.org/b/id/123-L.jpg")).toBe(false);
    expect(quoteCardCoverAllowed("https://example.com/cover.jpg")).toBe(false);
    expect(quoteCardCoverAllowed("https://169.254.169.254/latest")).toBe(false);
    expect(quoteCardCoverAllowed("not a url")).toBe(false);
    expect(quoteCardCoverAllowed(null)).toBe(false);
  });

  it("follows an Open Library cover to the Internet Archive and on to its servers", () => {
    const first = "https://covers.openlibrary.org/b/id/13012357-L.jpg";
    const second = "https://archive.org/download/olcovers1301/olcovers1301-L.zip/13012357-L.jpg";
    const third = "https://ia800505.us.archive.org/view_archive.php?archive=/35/items/olcovers1301/olcovers1301-L.zip&file=13012357-L.jpg";
    expect(quoteCardCoverAllowed(second)).toBe(true);
    expect(quoteCardCoverNext(first, second)).toBe(second);
    expect(quoteCardCoverNext(second, third)).toBe(third);
    // Sent on over plain http: asked over https instead.
    expect(quoteCardCoverNext(first, second.replace("https:", "http:"))).toBe(second);
    // A relative Location is read against where it came from.
    expect(quoteCardCoverNext(second, "/0/items/x.jpg")).toBe("https://archive.org/0/items/x.jpg");
    expect(quoteCardCoverNext(first, "https://example.com/a.jpg")).toBeNull();
    expect(quoteCardCoverNext(first, "https://notarchive.org/a.jpg")).toBeNull();
    expect(quoteCardCoverNext(first, "http://169.254.169.254/latest")).toBeNull();
    expect(quoteCardCoverNext(first, "https://archive.org:8443/a.jpg")).toBeNull();
    expect(quoteCardCoverNext(first, null)).toBeNull();
  });

  it("allows a reader's own uploaded cover art from the project's storage only", () => {
    const storage = "https://abc.supabase.co";
    expect(quoteCardCoverAllowed("https://abc.supabase.co/storage/v1/object/public/covers/u1/x.jpg", storage)).toBe(true);
    expect(quoteCardCoverAllowed("https://abc.supabase.co/storage/v1/object/public/avatars/u1/x.jpg", storage)).toBe(false);
    expect(quoteCardCoverAllowed("https://evil.supabase.co/storage/v1/object/public/covers/u1/x.jpg", storage)).toBe(false);
    expect(quoteCardCoverAllowed("https://abc.supabase.co/storage/v1/object/public/covers/u1/x.jpg")).toBe(false);
  });

  it("names the file after the book", () => {
    expect(quoteCardFileName("Frankenstein; or, The Modern Prometheus")).toBe("frankenstein-or-the-modern-prometheus-quote.png");
    expect(quoteCardFileName("")).toBe("book-quote.png");
  });
});
