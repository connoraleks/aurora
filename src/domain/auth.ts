import { z } from "zod";

/** Matches `auth.minimum_password_length` in supabase/config.jsonc. bcrypt ignores bytes past 72. */
export const MIN_PASSWORD_LENGTH = 8;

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
