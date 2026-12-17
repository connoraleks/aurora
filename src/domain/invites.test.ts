import { describe, expect, it } from "vitest";
import { clubIdFromPath, formatInviteCode, inviteCodeFromPath, inviteDevice, normalizeInviteCode } from "./invites";

describe("invite codes", () => {
  it("normalizes typed codes", () => {
    expect(normalizeInviteCode("abcde-fghjk ")).toBe("ABCDEFGHJK");
    expect(formatInviteCode("ABCDEFGHJK")).toBe("ABCDE-FGHJK");
  });

  it("reads the code from a sign-in's next path", () => {
    expect(inviteCodeFromPath("/join/n7j9z-83nqa")).toBe("N7J9Z83NQA");
    expect(inviteCodeFromPath("/join/N7J9Z83NQA?failed=1")).toBe("N7J9Z83NQA");
    expect(inviteCodeFromPath("/books/123")).toBeNull();
    expect(inviteCodeFromPath("/join/")).toBeNull();
    expect(inviteCodeFromPath(null)).toBeNull();
  });

  it("reads the club id where joining lands", () => {
    const id = "6f1c2d3e-4a5b-4c6d-8e7f-0123456789ab";
    expect(clubIdFromPath(`/clubs/${id}`)).toBe(id);
    expect(clubIdFromPath(`/clubs/${id.toUpperCase()}/books/x`)).toBe(id);
    expect(clubIdFromPath("/clubs/not-an-id")).toBeNull();
    expect(clubIdFromPath("/home")).toBeNull();
  });

  it("picks the app line by device", () => {
    expect(inviteDevice("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Safari")).toBe("iphone");
    expect(inviteDevice("Mozilla/5.0 (Linux; Android 15; Pixel 9) Chrome/131 Mobile")).toBe("android");
    expect(inviteDevice("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Safari")).toBe("other");
    expect(inviteDevice(undefined)).toBe("other");
  });
});
