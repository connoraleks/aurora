import { describe, expect, it } from "vitest";
import { linkLeavesPage, textChanged } from "./unsaved-text";

describe("textChanged", () => {
  it("nothing typed is nothing to lose", () => {
    expect(textChanged("")).toBe(false);
    expect(textChanged("  \n ")).toBe(false);
  });

  it("words typed are something to lose", () => {
    expect(textChanged("Loved the ending")).toBe(true);
  });

  it("an edit counts only when the words changed", () => {
    expect(textChanged("Loved it", "Loved it")).toBe(false);
    expect(textChanged("Loved it\n", "Loved it")).toBe(false);
    expect(textChanged("Loved it, mostly", "Loved it")).toBe(true);
    expect(textChanged("", "Loved it")).toBe(true);
  });
});

describe("linkLeavesPage", () => {
  const here = "https://bookworms.live/books/abc?was=reading";

  it("another page of the site takes the text with it", () => {
    expect(linkLeavesPage("/home", here)).toBe(true);
    expect(linkLeavesPage("https://bookworms.live/shelf", here)).toBe(true);
  });

  it("the same page with other filters counts as leaving", () => {
    expect(linkLeavesPage("/books/abc?rate=1", here)).toBe(true);
  });

  it("a spot on the same page keeps the text", () => {
    expect(linkLeavesPage("#log", here)).toBe(false);
    expect(linkLeavesPage("/books/abc?was=reading#review", here)).toBe(false);
  });

  it("another site is left to the browser's own question", () => {
    expect(linkLeavesPage("https://openlibrary.org/works/OL1W", here)).toBe(false);
  });

  it("an address that can't be read is left alone", () => {
    expect(linkLeavesPage("http://[", "not a url")).toBe(false);
  });
});
