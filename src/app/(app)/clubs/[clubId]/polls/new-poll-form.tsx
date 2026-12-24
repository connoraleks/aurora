"use client";

import { useActionState, useEffect, useRef, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { createPollAction, type PollFormState } from "./actions";

export function NewPollForm({ clubId }: { clubId: string }) {
  const [state, action, pending] = useActionState<PollFormState, FormData>(createPollAction, {});
  const [count, setCount] = useState(3);
  const form = useRef<HTMLFormElement>(null);
  // "Start a poll" in the club's menu lands here (#new), under the polls on a phone: ready to type.
  useEffect(() => {
    if (window.location.hash === "#new") form.current?.querySelector<HTMLInputElement>('[name="question"]')?.focus({ preventScroll: true });
  }, []);
  return (
    <form ref={form} action={action} className="flex flex-col gap-4">
      <input type="hidden" name="clubId" value={clubId} />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Field label="Question">{(p) => <Input {...p} name="question" required maxLength={300} placeholder="Which night works best?" />}</Field>
      <fieldset className="flex flex-col gap-2">
        <legend className="mb-1.5 text-sm font-medium">Options</legend>
        {Array.from({ length: count }, (_, i) => (
          <Input key={i} name="option" maxLength={120} aria-label={`Option ${i + 1}`} placeholder={`Option ${i + 1}`} required={i < 2} />
        ))}
        {count < 10 && (
          <Button size="sm" variant="ghost" edge="start" className="self-start" onClick={() => setCount((c) => c + 1)}>
            + Add option
          </Button>
        )}
      </fieldset>
      <label className="flex items-center gap-2 text-sm">
        <input type="checkbox" name="allowMultiple" className="size-5 shrink-0 accent-accent" />
        Let people pick more than one
      </label>
      <div>
        <Button type="submit" disabled={pending}>
          {pending ? "Creating…" : "Create poll"}
        </Button>
      </div>
    </form>
  );
}
