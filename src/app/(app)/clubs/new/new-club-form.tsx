"use client";

import { useActionState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input, Textarea } from "@/components/ui/field";
import { createClubAction, type FormState } from "../actions";

export function NewClubForm() {
  const [state, action, pending] = useActionState<FormState, FormData>(createClubAction, {});
  return (
    <form action={action} className="flex flex-col gap-5">
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Field label="Club name" error={state.fieldErrors?.name}>
        {(props) => <Input {...props} name="name" maxLength={80} required autoFocus />}
      </Field>
      <Field label="Description" hint="Optional. What you read, when you meet." error={state.fieldErrors?.description}>
        {(props) => <Textarea {...props} name="description" maxLength={1000} />}
      </Field>
      <div>
        <Button type="submit" disabled={pending}>
          {pending ? "Creating…" : "Create club"}
        </Button>
      </div>
    </form>
  );
}
