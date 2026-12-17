"use client";

import Link from "next/link";
import { useState, type FormEvent, type ReactNode } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { AppleLogo, GoogleLogo } from "@/components/provider-logos";
import { MIN_PASSWORD_LENGTH } from "@/domain/limits";
import { browserClient } from "@/lib/supabase/lazy-client";
import {
  continueWithEmailAction,
  passwordSignInAction,
  sendCodeAction,
  setPasswordAction,
  verifyCodeAction,
  type AuthResult,
  type ContinueResult,
} from "./actions";

/**
 * Email first, like most apps: Apple/Google or an email; then a password if the account has
 * one, otherwise a 6-digit code (which also creates new accounts). After a code sign-in we
 * offer to add a password.
 */
type Step =
  | { kind: "email" }
  | { kind: "password"; email: string }
  | { kind: "code"; email: string }
  | { kind: "set-password"; email: string };

const OFFLINE = "Couldn't reach Book Worms. Check your connection and try again.";

export function SignInForm({
  next,
  initialError,
  joiningClub,
  appleEnabled,
  googleEnabled,
}: {
  next: string;
  initialError: string | null;
  /** The club an invite link is joining, once they're signed in. */
  joiningClub?: string | null;
  appleEnabled: boolean;
  googleEnabled: boolean;
}) {
  const [step, setStep] = useState<Step>({ kind: "email" });
  const [email, setEmail] = useState("");
  const [error, setError] = useState<string | null>(initialError ? "That sign-in didn't work. Try again." : null);
  const [pending, setPending] = useState(false);

  async function run<R extends AuthResult | ContinueResult>(
    action: () => Promise<R>,
    onOk: (result: Extract<R, { ok: true }>) => void,
  ) {
    setPending(true);
    setError(null);
    const result = await action().catch(() => ({ ok: false, error: OFFLINE }) as R);
    setPending(false);
    if (!result.ok) return setError(result.error);
    onOk(result as Extract<R, { ok: true }>);
  }

  function go(next: Step) {
    setError(null);
    setStep(next);
  }

  function finish() {
    setPending(true);
    // One full page load. A client-side replace plus refresh raced the server's own redirects
    // (/sign-in -> /home -> /welcome for a new account) and could bounce between pages.
    window.location.assign(next);
  }

  function submitEmail(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const address = email.trim().toLowerCase();
    void run(
      () => continueWithEmailAction(address),
      (result) => go({ kind: result.method, email: address }),
    );
  }

  function submitPassword(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (step.kind !== "password") return;
    const password = String(new FormData(event.currentTarget).get("password") ?? "");
    void run(() => passwordSignInAction(step.email, password), finish);
  }

  function emailCode(address: string) {
    void run(
      () => sendCodeAction(address),
      () => go({ kind: "code", email: address }),
    );
  }

  function submitCode(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (step.kind !== "code") return;
    const code = String(new FormData(event.currentTarget).get("code") ?? "");
    void run(
      () => verifyCodeAction(step.email, code),
      (result) => (result.hasPassword ? finish() : go({ kind: "set-password", email: step.email })),
    );
  }

  function submitNewPassword(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const password = String(new FormData(event.currentTarget).get("new-password") ?? "");
    void run(() => setPasswordAction(password), finish);
  }

  async function oauth(provider: "apple" | "google") {
    setPending(true);
    setError(null);
    const redirectTo = `${window.location.origin}/auth/callback?next=${encodeURIComponent(next)}`;
    const { error } = await browserClient()
      .then((supabase) => supabase.auth.signInWithOAuth({ provider, options: { redirectTo } }))
      .catch(() => ({ error: { message: OFFLINE } }));
    if (error) {
      setPending(false);
      setError(OFFLINE);
    }
  }

  const changeEmail = (
    <button
      type="button"
      className="font-medium text-ink underline-offset-4 hover:underline"
      onClick={() => go({ kind: "email" })}
    >
      Change
    </button>
  );

  return (
    <div className="flex flex-col gap-6">
      {step.kind === "email" &&
        (joiningClub ? (
          <Heading title={`Join ${joiningClub}`}>Sign in or create an account. You&rsquo;ll be in the club right after.</Heading>
        ) : (
          <Heading title="Welcome in">Sign in or create an account.</Heading>
        ))}
      {step.kind === "password" && (
        <Heading title="Welcome back">
          {step.email} · {changeEmail}
        </Heading>
      )}
      {step.kind === "code" && (
        <Heading title="Check your email">
          We sent a 6-digit code to {step.email}. {changeEmail}
        </Heading>
      )}
      {step.kind === "set-password" && (
        <Heading title="Add a password?">Sign in faster next time, on any device.</Heading>
      )}

      {error && <Alert tone="danger">{error}</Alert>}

      {step.kind === "email" && (
        <>
          {(appleEnabled || googleEnabled) && (
            <div className="flex flex-col gap-3">
              {appleEnabled && (
                <Button variant="secondary" size="lg" disabled={pending} onClick={() => oauth("apple")}>
                  <AppleLogo />
                  Continue with Apple
                </Button>
              )}
              {googleEnabled && (
                <Button variant="secondary" size="lg" disabled={pending} onClick={() => oauth("google")}>
                  <GoogleLogo />
                  Continue with Google
                </Button>
              )}
            </div>
          )}
          {(appleEnabled || googleEnabled) && (
            <div className="flex items-center gap-3 text-xs text-ink-faint">
              <span className="h-px flex-1 bg-line" /> or <span className="h-px flex-1 bg-line" />
            </div>
          )}
          <form key="email" onSubmit={submitEmail} className="flex flex-col gap-4">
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
            <Button type="submit" size="lg" disabled={pending}>
              {pending ? "One moment…" : "Continue"}
            </Button>
          </form>
          <p className="text-sm text-ink-faint">
            By continuing you agree to the{" "}
            <Link href="/terms" className="underline underline-offset-4">
              Terms of Use
            </Link>{" "}
            and{" "}
            <Link href="/privacy" className="underline underline-offset-4">
              Privacy Policy
            </Link>
            . No abusive or objectionable content.
          </p>
        </>
      )}

      {step.kind === "password" && (
        <form key="password" onSubmit={submitPassword} className="flex flex-col gap-4">
          {/* Lets password managers match the saved login. */}
          <input type="email" name="username" autoComplete="username" value={step.email} readOnly hidden />
          <Field label="Password">
            {(props) => (
              <Input {...props} name="password" type="password" autoComplete="current-password" required autoFocus />
            )}
          </Field>
          <Button type="submit" size="lg" disabled={pending}>
            {pending ? "Signing in…" : "Sign in"}
          </Button>
          <Button variant="ghost" size="sm" disabled={pending} onClick={() => emailCode(step.email)}>
            Forgot it? Email me a code
          </Button>
        </form>
      )}

      {step.kind === "code" && (
        // The key makes React mount a fresh input, so nothing typed earlier carries over.
        <form key="code" onSubmit={submitCode} className="flex flex-col gap-4" noValidate>
          <Field label="Code">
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
            {pending ? "Checking…" : "Continue"}
          </Button>
          <Button variant="ghost" size="sm" disabled={pending} onClick={() => emailCode(step.email)}>
            Send a new code
          </Button>
        </form>
      )}

      {step.kind === "set-password" && (
        <form key="set-password" onSubmit={submitNewPassword} className="flex flex-col gap-4">
          <input type="email" name="username" autoComplete="username" value={step.email} readOnly hidden />
          <Field label="New password" hint={`At least ${MIN_PASSWORD_LENGTH} characters.`}>
            {(props) => (
              <Input
                {...props}
                name="new-password"
                type="password"
                autoComplete="new-password"
                minLength={MIN_PASSWORD_LENGTH}
                required
                autoFocus
              />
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
    </div>
  );
}

function Heading({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-2">
      <h1 className="font-display text-3xl font-semibold tracking-tight">{title}</h1>
      <p className="text-ink-muted">{children}</p>
    </div>
  );
}
