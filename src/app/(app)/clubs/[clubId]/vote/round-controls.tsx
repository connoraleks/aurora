"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { advanceRoundAction, startRoundAction, type ActivityFormState } from "./actions";

/** A book from the club's wishlists to tick. The page draws the row (WishedBook). */
export interface VoteBook {
  id: string;
  title: string;
  /** On more than one list, so it starts ticked. */
  shared: boolean;
  row: React.ReactNode;
}

export function StartRoundForm({ clubId, books }: { clubId: string; books: VoteBook[] }) {
  const [state, action, pending] = useActionState<ActivityFormState, FormData>(startRoundAction, {});
  const [ticked, setTicked] = useState(() => new Set(books.filter((b) => b.shared).map((b) => b.id)));
  const toggle = (id: string, on: boolean) =>
    setTicked((now) => {
      const next = new Set(now);
      if (on) next.add(id);
      else next.delete(id);
      return next;
    });
  return (
    <form action={action} className="flex flex-col gap-5">
      <input type="hidden" name="clubId" value={clubId} />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {books.length > 0 && (
        <ul className="grid grid-cols-1 gap-x-8 lg:grid-cols-2">
          {books.map((b) => (
            <li key={b.id} className="flex min-w-0 items-center gap-3 border-b border-line py-3">
              {/* The label is the box's whole 44px square; the rest of the row links to the book. */}
              <label className="-ml-2.5 grid size-11 shrink-0 cursor-pointer place-items-center">
                <input
                  type="checkbox"
                  name="book"
                  value={b.id}
                  checked={ticked.has(b.id)}
                  onChange={(e) => toggle(b.id, e.target.checked)}
                  aria-label={`Vote on ${b.title}`}
                  className="size-5 accent-accent"
                />
              </label>
              {b.row}
            </li>
          ))}
        </ul>
      )}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-[1fr_auto]">
        <Field label="Round name (optional)">{(p) => <Input {...p} name="title" maxLength={120} placeholder="February pick" />}</Field>
        <Field label="Nominations each">
          {(p) => <Input {...p} name="perMember" type="number" min={1} max={10} defaultValue={2} className="w-24" />}
        </Field>
      </div>
      <div>
        <Button type="submit" disabled={pending}>
          {pending
            ? "Starting…"
            : ticked.size > 0
              ? `Open nominations with ${ticked.size} ${ticked.size === 1 ? "book" : "books"}`
              : "Open nominations"}
        </Button>
      </div>
    </form>
  );
}

export function OpenVotingButton({ clubId, roundId }: { clubId: string; roundId: string }) {
  const [state, action, pending] = useActionState<ActivityFormState, FormData>(
    (_before, form) => advanceRoundAction(form),
    {},
  );
  return (
    <form action={action} className="flex flex-col items-start gap-2">
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="roundId" value={roundId} />
      <input type="hidden" name="from" value="nominating" />
      <Button type="submit" size="sm" disabled={pending}>
        {pending ? "Opening…" : "Open voting"}
      </Button>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
    </form>
  );
}
