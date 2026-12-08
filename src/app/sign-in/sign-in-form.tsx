"use client";

import { useRouter } from "next/navigation";
import { useState, type FormEvent } from "react";
import { z } from "zod";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { createClient } from "@/lib/supabase/client";

const emailSchema = z.email("Enter a valid email address.");
const codeSchema = z.string().regex(/^\d{6}$/, "The code is 6 digits.");

type Step = { kind: "email" } | { kind: "code"; email: string };

const OFFLINE = "Couldn't reach Book Worms. Check your connection and try again.";

function friendly(error: { status?: number; message: string }) {
  if (error.status === 429) return "Too many attempts. Wait a minute and try again.";
  if (!error.status || error.message === "Failed to fetch") return OFFLINE;
  return error.message;
}

export function SignInForm({
  next,
  initialError,
  appleEnabled,
  googleEnabled,
}: {
  next: string;
  initialError: string | null;
  appleEnabled: boolean;
  googleEnabled: boolean;
}) {
  const router = useRouter();
  const [step, setStep] = useState<Step>({ kind: "email" });
  const [error, setError] = useState<string | null>(initialError ? "That sign-in link didn't work. Try again." : null);
  const [pending, setPending] = useState(false);

  async function sendCode(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const parsed = emailSchema.safeParse(new FormData(event.currentTarget).get("email"));
    if (!parsed.success) return setError(parsed.error.issues[0].message);
    setPending(true);
    setError(null);
    const { error } = await createClient()
      .auth.signInWithOtp({ email: parsed.data, options: { shouldCreateUser: true } })
      .catch(() => ({ error: { message: OFFLINE } }));
    setPending(false);
    if (error) return setError(friendly(error));
    setStep({ kind: "code", email: parsed.data });
  }

  async function verifyCode(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (step.kind !== "code") return;
    const parsed = codeSchema.safeParse(String(new FormData(event.currentTarget).get("code") ?? "").replace(/\s/g, ""));
    if (!parsed.success) return setError(parsed.error.issues[0].message);
    setPending(true);
    setError(null);
    const { error } = await createClient()
      .auth.verifyOtp({ email: step.email, token: parsed.data, type: "email" })
      .catch(() => ({ error: { message: OFFLINE, status: undefined } }));
    if (error) {
      setPending(false);
      return setError(error.status ? "That code didn't work. Check it, or send a new one." : OFFLINE);
    }
    router.replace(next);
    router.refresh();
  }

  async function oauth(provider: "apple" | "google") {
    setPending(true);
    const redirectTo = `${window.location.origin}/auth/callback?next=${encodeURIComponent(next)}`;
    const { error } = await createClient().auth.signInWithOAuth({ provider, options: { redirectTo } });
    if (error) {
      setPending(false);
      setError(friendly(error));
    }
  }

  return (
    <div className="flex flex-col gap-6">
      {error && <Alert tone="danger">{error}</Alert>}

      {step.kind === "email" ? (
        <form key="email" onSubmit={sendCode} className="flex flex-col gap-4" noValidate>
          <Field label="Email">
            {(props) => <Input {...props} name="email" type="email" autoComplete="email" inputMode="email" required autoFocus />}
          </Field>
          <Button type="submit" size="lg" disabled={pending}>
            {pending ? "Sending…" : "Email me a code"}
          </Button>
        </form>
      ) : (
        // The key makes React mount a fresh input. Without it the email input element was
        // reused for the code step and kept the email as its value.
        <form key="code" onSubmit={verifyCode} className="flex flex-col gap-4" noValidate>
          <Field label="6-digit code" hint={<>Sent to {step.email}. It expires in an hour.</>}>
            {(props) => (
              <Input
                {...props}
                name="code"
                inputMode="numeric"
                autoComplete="one-time-code"
                maxLength={7}
                required
                autoFocus
                className="text-center font-mono text-2xl tracking-[0.4em]"
              />
            )}
          </Field>
          <Button type="submit" size="lg" disabled={pending}>
            {pending ? "Checking…" : "Sign in"}
          </Button>
          <Button variant="ghost" size="sm" onClick={() => (setStep({ kind: "email" }), setError(null))}>
            Use a different email
          </Button>
        </form>
      )}

      {(appleEnabled || googleEnabled) && step.kind === "email" && (
        <div className="flex flex-col gap-3">
          <div className="flex items-center gap-3 text-xs text-ink-faint">
            <span className="h-px flex-1 bg-line" /> or <span className="h-px flex-1 bg-line" />
          </div>
          {appleEnabled && (
            <Button variant="secondary" size="lg" disabled={pending} onClick={() => oauth("apple")}>
              Continue with Apple
            </Button>
          )}
          {googleEnabled && (
            <Button variant="secondary" size="lg" disabled={pending} onClick={() => oauth("google")}>
              Continue with Google
            </Button>
          )}
        </div>
      )}
    </div>
  );
}
