import { describe, expect, it } from "vitest";
import { codeSchema, hasPassword, parseAuthSettings, passwordSchema } from "./auth";

describe("auth", () => {
  it("accepts codes with spaces", () => {
    expect(codeSchema.parse("123 456")).toBe("123456");
    expect(codeSchema.safeParse("12345").success).toBe(false);
  });

  it("requires 8 to 72 character passwords", () => {
    expect(passwordSchema.safeParse("short").success).toBe(false);
    expect(passwordSchema.safeParse("long enough").success).toBe(true);
    expect(passwordSchema.safeParse("x".repeat(73)).success).toBe(false);
  });

  it("reads the has_password flag strictly", () => {
    expect(hasPassword({ has_password: true })).toBe(true);
    expect(hasPassword({ has_password: "true" })).toBe(false);
    expect(hasPassword(null)).toBe(false);
  });

  it("parses the providers Supabase reports", () => {
    expect(parseAuthSettings({ external: { apple: true, google: false, email: true } })).toEqual({ apple: true, google: false });
    expect(parseAuthSettings(null)).toEqual({ apple: false, google: false });
  });
});
