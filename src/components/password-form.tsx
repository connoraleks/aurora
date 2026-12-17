"use client";

import { useState, type FormEvent } from "react";
import { setPasswordAction } from "@/app/sign-in/actions";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { MIN_PASSWORD_LENGTH } from "@/domain/limits";

/** Set or change the password, so a new device needs no email code. */
export function PasswordForm({ email, hasPassword }: { email: string | null; hasPassword: boolean }) {
  const [status, setStatus] = useState<{ tone: "success" | "danger"; text: string } | null>(null);
  const [pending, setPending] = useState(false);
  const [saved, setSaved] = useState(hasPassword);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const password = String(new FormData(form).get("new-password") ?? "");
    setPending(true);
    const result = await setPasswordAction(password).catch(() => ({ ok: false as const, error: "Couldn't reach Book Worms. Try again." }));
    setPending(false);
    if (!result.ok) return setStatus({ tone: "danger", text: result.error });
    form.reset();
    setSaved(true);
    setStatus({ tone: "success", text: "Password saved. Use it with your email to sign in anywhere." });
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-4">
      <p className="text-sm text-ink-muted">
        {saved
          ? "You can sign in with your email and password, or with an emailed code."
          : "You sign in with an emailed code. Add a password to skip the code."}
      </p>
      {status && <Alert tone={status.tone}>{status.text}</Alert>}
      {email && <input type="email" name="username" autoComplete="username" value={email} readOnly hidden />}
      <Field label={saved ? "New password" : "Password"} hint={`At least ${MIN_PASSWORD_LENGTH} characters.`}>
        {(props) => <Input {...props} name="new-password" type="password" autoComplete="new-password" minLength={MIN_PASSWORD_LENGTH} required />}
      </Field>
      <div>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : saved ? "Change password" : "Set password"}
        </Button>
      </div>
    </form>
  );
}
