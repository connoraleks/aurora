import { describe, expect, it } from "vitest";
import { shelveNotice } from "./shelve";

describe("shelveNotice", () => {
  it("says nothing for a plain add", () => {
    expect(shelveNotice(null, "reading")).toBeNull();
  });
  it("calls Read to Reading now a re-read", () => {
    expect(shelveNotice("finished", "reading")).toBe("You'd already read this. Moved it to Reading now for a re-read.");
  });
  it("names both statuses for other moves", () => {
    expect(shelveNotice("want_to_read", "reading")).toBe("It was in Want to read. Moved it to Reading now.");
  });
  it("says when nothing changed", () => {
    expect(shelveNotice("reading", "reading")).toBe("Already in Reading now.");
  });
});
