"use server";

import {
  AUTH_MESSAGES,
  authErrorMessage,
  codeSchema,
  emailSchema,
  hasPassword,
  lookUpSignInMethod,
  passwordSchema,
} from "@/domain/auth";
import { createClient, getViewer } from "@/lib/supabase/server";

// These run on the server so the session cookie is set by our response, not by page script.
// Safari caps cookies written by script at 7 days, which signed people out every week.

export type AuthResult = { ok: true; hasPassword: boolean } | { ok: false; error: string };

const LOOKUP_FAILED = "Couldn't check that email. Try again in a moment.";

export type ContinueResult = { ok: true; method: "password" | "code" } | { ok: false; error: string };

/**
 * Email-first: accounts with a password get a password box; new and passwordless accounts are
 * emailed a code straight away, so there is no separate sign-up. If the lookup itself fails we
 * say so and send nothing: guessing "code" emailed a code to people who have a password.
 */
export async function continueWithEmailAction(email: string): Promise<ContinueResult> {
  const parsed = emailSchema.safeParse(email.trim().toLowerCase());
  if (!parsed.success) return { ok: false, error: parsed.error.issues[0].message };
  const supabase = await createClient();
  const method = await lookUpSignInMethod(() => supabase.rpc("sign_in_method", { p_email: parsed.data }));
  if (!method) return { ok: false, error: LOOKUP_FAILED };
  if (method === "password") return { ok: true, method: "password" };
  const sent = await sendCodeAction(parsed.data);
  return sent.ok ? { ok: true, method: "code" } : sent;
}

export async function sendCodeAction(email: string): Promise<AuthResult> {
  const parsed = emailSchema.safeParse(email.trim().toLowerCase());
  if (!parsed.success) return { ok: false, error: parsed.error.issues[0].message };
  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithOtp({ email: parsed.data, options: { shouldCreateUser: true } });
  if (error) return { ok: false, error: authErrorMessage(error, "send-code") };
  return { ok: true, hasPassword: false };
}

export async function verifyCodeAction(email: string, code: string): Promise<AuthResult> {
  const parsedEmail = emailSchema.safeParse(email.trim().toLowerCase());
  const parsedCode = codeSchema.safeParse(code);
  if (!parsedEmail.success) return { ok: false, error: parsedEmail.error.issues[0].message };
  if (!parsedCode.success) return { ok: false, error: parsedCode.error.issues[0].message };
  const supabase = await createClient();
  const { data, error } = await supabase.auth.verifyOtp({ email: parsedEmail.data, token: parsedCode.data, type: "email" });
  if (error || !data.user) return { ok: false, error: authErrorMessage(error ?? { status: 400 }, "verify-code") };
  return { ok: true, hasPassword: hasPassword(data.user.user_metadata) };
}

export async function passwordSignInAction(email: string, password: string): Promise<AuthResult> {
  const parsedEmail = emailSchema.safeParse(email.trim().toLowerCase());
  if (!parsedEmail.success) return { ok: false, error: parsedEmail.error.issues[0].message };
  if (!password) return { ok: false, error: "Enter your password." };
  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithPassword({ email: parsedEmail.data, password });
  if (error) return { ok: false, error: authErrorMessage(error, "password") };
  return { ok: true, hasPassword: true };
}

/** Sets or changes the signed-in user's password. */
export async function setPasswordAction(password: string): Promise<AuthResult> {
  if (!(await getViewer())) return { ok: false, error: "Your session ended. Sign in again." };
  const parsed = passwordSchema.safeParse(password);
  if (!parsed.success) return { ok: false, error: parsed.error.issues[0].message };
  const supabase = await createClient();
  const { error } = await supabase.auth.updateUser({ password: parsed.data, data: { has_password: true } });
  if (error) {
    if (error.code === "same_password") return { ok: true, hasPassword: true };
    if (error.code === "weak_password") return { ok: false, error: "Pick a less common password." };
    if (!error.status) return { ok: false, error: AUTH_MESSAGES.offline };
    if (error.status === 429) return { ok: false, error: AUTH_MESSAGES.tooMany };
    return { ok: false, error: error.status >= 500 ? AUTH_MESSAGES.serverDown : error.message };
  }
  return { ok: true, hasPassword: true };
}
