"use client";

import { useActionState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { advanceRoundAction, startRoundAction, type ActivityFormState } from "./actions";

export function StartRoundForm({ clubId }: { clubId: string }) {
  const [state, action, pending] = useActionState<ActivityFormState, FormData>(startRoundAction, {});
  return (
    <form action={action} className="flex flex-col gap-4">
      <input type="hidden" name="clubId" value={clubId} />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-[1fr_auto]">
        <Field label="Round name">{(p) => <Input {...p} name="title" required maxLength={120} placeholder="February pick" />}</Field>
        <Field label="Nominations each">
          {(p) => <Input {...p} name="perMember" type="number" min={1} max={10} defaultValue={2} className="w-24" />}
        </Field>
      </div>
      <div>
        <Button type="submit" disabled={pending}>
          {pending ? "Starting…" : "Open nominations"}
        </Button>
      </div>
    </form>
  );
}

export function AdvanceRoundButton({ clubId, roundId, label }: { clubId: string; roundId: string; label: string }) {
  const [state, action, pending] = useActionState<ActivityFormState, FormData>(advanceRoundAction, {});
  return (
    <form action={action} className="flex flex-col items-start gap-2">
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="roundId" value={roundId} />
      <Button type="submit" size="sm" disabled={pending}>
        {pending ? "Working…" : label}
      </Button>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
    </form>
  );
}
