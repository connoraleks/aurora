import { describe, expect, it, vi } from "vitest";
import {
  AUTH_MESSAGES,
  authErrorMessage,
  codeSchema,
  emailSchema,
  hasPassword,
  lookUpSignInMethod,
  parseAuthSettings,
  passwordSchema,
} from "./auth";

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

  it("reads the sign-in method from the lookup", async () => {
    expect(await lookUpSignInMethod(async () => ({ data: "password", error: null }))).toBe("password");
    expect(await lookUpSignInMethod(async () => ({ data: "code", error: null }))).toBe("code");
    expect(await lookUpSignInMethod(async () => ({ data: null, error: null }))).toBe("code");
  });

  it("tries the sign-in lookup a second time before giving up", async () => {
    const flaky = vi
      .fn<() => Promise<{ data: unknown; error: unknown }>>()
      .mockResolvedValueOnce({ data: null, error: { message: "timeout" } })
      .mockResolvedValueOnce({ data: "password", error: null });
    expect(await lookUpSignInMethod(flaky)).toBe("password");
    expect(flaky).toHaveBeenCalledTimes(2);

    const thrown = vi
      .fn<() => Promise<{ data: unknown; error: unknown }>>()
      .mockRejectedValueOnce(new Error("fetch failed"))
      .mockResolvedValueOnce({ data: "code", error: null });
    expect(await lookUpSignInMethod(thrown)).toBe("code");
  });

  it("never guesses a sign-in method when the lookup keeps failing", async () => {
    const down = vi.fn(async () => ({ data: null, error: { message: "unreachable" } }));
    expect(await lookUpSignInMethod(down)).toBeNull();
    expect(down).toHaveBeenCalledTimes(2);
  });
  // TestFlight report 2026-12-12: the email service refused to send, and the form showed
  // Supabase's raw "Error sending magic link email".
  it("says the code email couldn't be sent when the email service fails", () => {
    const smtp = { status: 500, code: "unexpected_failure", message: "Error sending magic link email" };
    expect(authErrorMessage(smtp, "send-code")).toBe(AUTH_MESSAGES.emailNotSent);
    expect(authErrorMessage({ ...smtp, message: "Error sending confirmation email" }, "send-code")).toBe(AUTH_MESSAGES.emailNotSent);
    expect(authErrorMessage(smtp, "verify-code")).toBe(AUTH_MESSAGES.serverDown);
  });

  it("calls a malformed address an email problem, not a code problem", () => {
    const invalid = { status: 400, code: "validation_failed", message: "Unable to validate email address: invalid format" };
    expect(authErrorMessage(invalid, "send-code")).toBe(AUTH_MESSAGES.badEmail);
    expect(authErrorMessage({ status: 400, code: "email_address_invalid", message: "" }, "send-code")).toBe(AUTH_MESSAGES.badEmail);
    expect(emailSchema.safeParse("reader@example").success).toBe(false);
    expect(emailSchema.safeParse("reader+club@example.com").success).toBe(true);
  });

  it("keeps rate limits, offline and wrong codes or passwords apart", () => {
    expect(authErrorMessage({ status: 429, code: "over_email_send_rate_limit" }, "send-code")).toBe(AUTH_MESSAGES.tooMany);
    expect(authErrorMessage({ message: "fetch failed" }, "send-code")).toBe(AUTH_MESSAGES.offline);
    expect(authErrorMessage({ status: 403, code: "otp_expired" }, "verify-code")).toBe(AUTH_MESSAGES.badCode);
    expect(authErrorMessage({ status: 400, code: "invalid_credentials" }, "password")).toBe(AUTH_MESSAGES.badPassword);
  });
});
