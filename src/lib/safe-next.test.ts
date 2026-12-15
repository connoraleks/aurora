import { describe, expect, it } from "vitest";
import { safeNextPath } from "./safe-next";

describe("safeNextPath", () => {
  it("allows local paths and rejects everything else", () => {
    expect(safeNextPath("/clubs/1?tab=a")).toBe("/clubs/1?tab=a");
    expect(safeNextPath("//evil.com")).toBe("/home");
    expect(safeNextPath("/\\evil.com")).toBe("/home");
    expect(safeNextPath("https://evil.com")).toBe("/home");
    // Dot segments resolve away and leave "//evil.com" as the path.
    expect(safeNextPath("/.//evil.com")).toBe("/home");
    expect(safeNextPath("/..//evil.com")).toBe("/home");
    expect(safeNextPath("/%2e//evil.com")).toBe("/home");
    expect(safeNextPath("/a/..//evil.com")).toBe("/home");
    expect(safeNextPath(null)).toBe("/home");
    // Browsers strip tabs and newlines from URLs, which would turn these into "//evil.com".
    expect(safeNextPath("/\t/evil.com")).toBe("/home");
    expect(safeNextPath("/\n/evil.com")).toBe("/home");
    expect(safeNextPath("/join/ABC")).toBe("/join/ABC");
  });
});
