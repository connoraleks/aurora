"use client";

import { useActionState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { HEARD_FROM } from "@/domain/signup-answers";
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
            <Input {...props} name="username" defaultValue={username} maxLength={24} required autoCapitalize="none" spellCheck={false} className="border-0 bg-transparent shadow-none" />
          </div>
        )}
      </Field>
      <HeardFromPicker />
      <Button type="submit" size="lg" disabled={pending}>
        {pending ? "Saving…" : "Continue"}
      </Button>
    </form>
  );
}

/**
 * "How did you hear about Book Worms?": one tap, and fine to skip. Native radio buttons in a
 * fieldset (so screen readers and arrow keys work), drawn as chips.
 */
function HeardFromPicker() {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="mb-2 flex flex-col gap-0.5">
        <span className="text-sm font-medium text-ink">How did you hear about Book Worms?</span>
        <span className="text-sm text-ink-muted">Optional. It helps us find more readers like you.</span>
      </legend>
      <div className="flex flex-wrap gap-2">
        {HEARD_FROM.map((choice) => (
          <label key={choice.key} className="cursor-pointer">
            <input type="radio" name="heard_from" value={choice.key} className="peer sr-only" />
            <span className="inline-flex min-h-11 items-center rounded-full border border-field-edge px-4 text-sm text-ink-muted transition-colors peer-checked:border-transparent peer-checked:bg-primary peer-checked:text-primary-ink peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-focus peer-not-checked:hover:text-ink">
              {choice.label}
            </span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}
