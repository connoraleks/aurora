"use client";

import { useRouter } from "next/navigation";
import { useState, type FormEvent } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { MIN_PASSWORD_LENGTH } from "@/domain/auth";
import { createClient } from "@/lib/supabase/client";
import { passwordSignInAction, sendCodeAction, setPasswordAction, verifyCodeAction, type AuthResult } from "./actions";

type Step = { kind: "start" } | { kind: "code"; email: string } | { kind: "set-password"; email: string };

const OFFLINE = "Couldn't reach Book Worms. Check your connection and try again.";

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
  const [step, setStep] = useState<Step>({ kind: "start" });
  const [email, setEmail] = useState("");
  const [error, setError] = useState<string | null>(initialError ? "That sign-in didn't work. Try again." : null);
  const [pending, setPending] = useState(false);

  async function run(action: () => Promise<AuthResult>, onOk: (result: Extract<AuthResult, { ok: true }>) => void) {
    setPending(true);
    setError(null);
    const result = await action().catch((): AuthResult => ({ ok: false, error: OFFLINE }));
    if (!result.ok) {
      setPending(false);
      setError(result.error);
      return;
    }
    onOk(result);
    setPending(false);
  }

  function finish() {
    setPending(true);
    router.replace(next);
    router.refresh();
  }

  function signInWithPassword(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const password = String(new FormData(event.currentTarget).get("password") ?? "");
    if (!password) return sendCode();
    void run(() => passwordSignInAction(email, password), finish);
  }

  function sendCode() {
    void run(
      () => sendCodeAction(email),
      () => setStep({ kind: "code", email: email.trim().toLowerCase() }),
    );
  }

  function verifyCode(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (step.kind !== "code") return;
    const code = String(new FormData(event.currentTarget).get("code") ?? "");
    void run(
      () => verifyCodeAction(step.email, code),
      (result) => (result.hasPassword ? finish() : setStep({ kind: "set-password", email: step.email })),
    );
  }

  function savePassword(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const password = String(new FormData(event.currentTarget).get("new-password") ?? "");
    void run(() => setPasswordAction(password), finish);
  }

  async function oauth(provider: "apple" | "google") {
    setPending(true);
    setError(null);
    const redirectTo = `${window.location.origin}/auth/callback?next=${encodeURIComponent(next)}`;
    const { error } = await createClient()
      .auth.signInWithOAuth({ provider, options: { redirectTo } })
      .catch(() => ({ error: { message: OFFLINE } }));
    if (error) {
      setPending(false);
      setError(OFFLINE);
    }
  }

  return (
    <div className="flex flex-col gap-6">
      {error && <Alert tone="danger">{error}</Alert>}

      {step.kind === "start" && (
        <form key="start" onSubmit={signInWithPassword} className="flex flex-col gap-4">
          <Field label="Email">
            {(props) => (
              <Input
                {...props}
                name="email"
                type="email"
                autoComplete="username"
                inputMode="email"
                required
                autoFocus
                value={email}
                onChange={(event) => setEmail(event.target.value)}
              />
            )}
          </Field>
          <Field label="Password" hint="No password yet? Leave it blank and we'll email you a code.">
            {(props) => <Input {...props} name="password" type="password" autoComplete="current-password" />}
          </Field>
          <Button type="submit" size="lg" disabled={pending}>
            {pending ? "Signing in…" : "Sign in"}
          </Button>
          <Button variant="ghost" size="sm" disabled={pending || !email.includes("@")} onClick={sendCode}>
            Email me a code instead
          </Button>
        </form>
      )}

      {step.kind === "code" && (
        // The key makes React mount a fresh input, so the email value isn't carried into the code box.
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
          <Button variant="ghost" size="sm" onClick={() => (setStep({ kind: "start" }), setError(null))}>
            Back
          </Button>
        </form>
      )}

      {step.kind === "set-password" && (
        <form key="set-password" onSubmit={savePassword} className="flex flex-col gap-4">
          <div className="flex flex-col gap-1">
            <h2 className="font-display text-xl font-semibold">Skip the code next time?</h2>
            <p className="text-sm text-ink-muted">Add a password and your password manager can sign you in on any device.</p>
          </div>
          {/* Tells password managers which account this password belongs to. */}
          <input type="email" name="username" autoComplete="username" value={step.email} readOnly hidden />
          <Field label="New password" hint={`At least ${MIN_PASSWORD_LENGTH} characters.`}>
            {(props) => (
              <Input {...props} name="new-password" type="password" autoComplete="new-password" minLength={MIN_PASSWORD_LENGTH} required autoFocus />
            )}
          </Field>
          <Button type="submit" size="lg" disabled={pending}>
            {pending ? "Saving…" : "Save password"}
          </Button>
          <Button variant="ghost" size="sm" disabled={pending} onClick={finish}>
            Not now
          </Button>
        </form>
      )}

      {(appleEnabled || googleEnabled) && step.kind === "start" && (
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
