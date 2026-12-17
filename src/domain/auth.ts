import { z } from "zod";
import { MIN_PASSWORD_LENGTH } from "./limits";

// Client components import it from ./limits, which has no zod.
export { MIN_PASSWORD_LENGTH };

export const emailSchema = z.email("Enter a valid email address.");

export const codeSchema = z
  .string()
  .transform((value) => value.replace(/\s/g, ""))
  .pipe(z.string().regex(/^\d{6}$/, "The code is 6 digits."));

export const passwordSchema = z
  .string()
  .min(MIN_PASSWORD_LENGTH, `Use at least ${MIN_PASSWORD_LENGTH} characters.`)
  .max(72, "Use 72 characters or fewer.");

/**
 * Accounts start with an email code and may add a password later. Supabase doesn't say whether
 * a user has one, so we record it in user metadata when it is set. It only decides whether to
 * offer "set a password" — never anything security-related.
 */
export function hasPassword(metadata: Record<string, unknown> | null | undefined): boolean {
  return metadata?.has_password === true;
}

export type SignInMethod = "password" | "code";

/**
 * Asks which sign-in an email uses, trying once more if the first lookup fails. Null means both
 * tries failed: the caller shows an error instead of guessing "code", which would email a code
 * to someone who has a password and leave them wondering where the password box went.
 */
export async function lookUpSignInMethod(
  lookup: () => PromiseLike<{ data: unknown; error: unknown }>,
): Promise<SignInMethod | null> {
  for (let attempt = 0; attempt < 2; attempt += 1) {
    try {
      const { data, error } = await lookup();
      if (!error) return data === "password" ? "password" : "code";
    } catch {
      // A thrown network failure counts the same as an error result.
    }
  }
  return null;
}

/** Which sign-in providers the Supabase project has switched on (GET /auth/v1/settings). */
export interface AuthProviders {
  apple: boolean;
  google: boolean;
}

export function parseAuthSettings(body: unknown): AuthProviders {
  const external = (body as { external?: Record<string, unknown> } | null)?.external ?? {};
  return { apple: external.apple === true, google: external.google === true };
}

/** What the sign-in form was doing when Supabase answered with an error. */
export type AuthAction = "send-code" | "verify-code" | "password";

/** Sign-in error wording. ios/Aurora/Auth/SignInErrors.swift says the same things. */
export const AUTH_MESSAGES = {
  offline: "Couldn't reach Book Worms. Try again in a moment.",
  tooMany: "Too many tries. Wait a minute and try again.",
  badEmail: "Enter a valid email address.",
  emailNotSent: "We couldn't email your code just now. Try again in a few minutes.",
  badCode: "That code didn't work. Check the latest email, or send a new one.",
  badPassword: "That password isn't right. Try again, or email yourself a code.",
  serverDown: "Something went wrong on our end. Try again in a moment.",
} as const;

/**
 * Turns a Supabase auth error into words for the sign-in form. A tester once saw "Error sending
 * magic link email" when the email service refused to send, and a mistyped address was shown as
 * a bad code; this keeps the message about the step the person is on.
 */
export function authErrorMessage(
  error: { status?: number; code?: string; message?: string },
  action: AuthAction,
): string {
  const code = error.code ?? "";
  const text = (error.message ?? "").toLowerCase();
  if (!error.status) return AUTH_MESSAGES.offline;
  if (error.status === 429 || code.startsWith("over_")) return AUTH_MESSAGES.tooMany;
  if (code === "email_address_invalid" || (code === "validation_failed" && text.includes("email"))) {
    return AUTH_MESSAGES.badEmail;
  }
  if (error.status >= 500) return action === "send-code" ? AUTH_MESSAGES.emailNotSent : AUTH_MESSAGES.serverDown;
  if (action === "verify-code") return AUTH_MESSAGES.badCode;
  if (action === "password") return AUTH_MESSAGES.badPassword;
  return AUTH_MESSAGES.serverDown;
}
