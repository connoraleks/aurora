"use client";

import { useActionState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { completeProfileAction, type WelcomeState } from "./actions";

export function WelcomeForm({ username, displayName, next }: { username: string; displayName: string; next: string }) {
  const [state, action, pending] = useActionState<WelcomeState, FormData>(completeProfileAction, {});
  return (
    <form action={action} className="flex flex-col gap-5">
      <input type="hidden" name="next" value={next} />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Field label="Your name" error={state.fieldErrors?.display_name}>
        {(props) => <Input {...props} name="display_name" defaultValue={displayName} maxLength={60} required autoComplete="name" />}
      </Field>
      <Field label="Username" hint="Lowercase letters, numbers and underscores." error={state.fieldErrors?.username}>
        {(props) => (
          <div className="flex items-center rounded-xl border border-field-edge bg-surface-sunken focus-within:border-focus">
            <span className="pl-3 text-ink-faint">@</span>
            <Input {...props} name="username" defaultValue={username} maxLength={24} required autoCapitalize="none" spellCheck={false} className="border-0 shadow-none" />
          </div>
        )}
      </Field>
      <Button type="submit" size="lg" disabled={pending}>
        {pending ? "Saving…" : "Continue"}
      </Button>
    </form>
  );
}
