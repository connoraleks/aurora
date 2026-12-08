import { describe, expect, it } from "vitest";
import { safeNextPath } from "./safe-next";

describe("safeNextPath", () => {
  it("allows local paths and rejects everything else", () => {
    expect(safeNextPath("/clubs/1?tab=a")).toBe("/clubs/1?tab=a");
    expect(safeNextPath("//evil.com")).toBe("/home");
    expect(safeNextPath("/\\evil.com")).toBe("/home");
    expect(safeNextPath("https://evil.com")).toBe("/home");
    expect(safeNextPath(null)).toBe("/home");
  });
});
