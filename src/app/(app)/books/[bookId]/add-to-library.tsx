"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { localToday } from "@/domain/days";
import { shelveAsReadAction, shelveBookAction, type FormState } from "../actions";
import { RatingInput } from "./review-form";

/**
 * A book that isn't in your library yet: want to read it, reading it now, or already read it.
 * "Already read" asks when you finished (optional) and for a rating (optional), like the app.
 */
export function AddToLibrary({ bookId }: { bookId: string }) {
  const [alreadyRead, setAlreadyRead] = useState(false);
  return (
    <div className="flex w-full max-w-sm flex-col items-center gap-4">
      {/* The three never fit on one line in this card, and wrapped two and one, off-center. So: the
          main one across the top, the other two sharing the line under it. */}
      <div className="grid w-full grid-cols-2 gap-2">
        <form action={shelveBookAction} className="col-span-2">
          <input type="hidden" name="bookId" value={bookId} />
          <input type="hidden" name="status" value="want_to_read" />
          <Button type="submit" className="w-full">
            Want to read
          </Button>
        </form>
        <form action={shelveBookAction}>
          <input type="hidden" name="bookId" value={bookId} />
          <input type="hidden" name="status" value="reading" />
          <Button type="submit" variant="secondary" className="w-full px-3">
            Reading now
          </Button>
        </form>
        <Button type="button" variant="secondary" className="px-3" aria-expanded={alreadyRead} onClick={() => setAlreadyRead((v) => !v)}>
          Already read
        </Button>
      </div>
      {alreadyRead && <AlreadyReadForm bookId={bookId} />}
    </div>
  );
}

function AlreadyReadForm({ bookId }: { bookId: string }) {
  const [state, action, pending] = useActionState<FormState, FormData>(shelveAsReadAction, {});
  const [rating, setRating] = useState<number | null>(null);
  const [today] = useState(() => localToday());
  return (
    <form action={action} className="flex w-full flex-col gap-3 text-left">
      <input type="hidden" name="bookId" value={bookId} />
      <input type="hidden" name="rating" value={rating ?? ""} />
      <label className="flex flex-col gap-1 text-sm text-ink-muted">
        Finished on (optional)
        <Input type="date" name="finishedOn" max={today} className="h-10" />
      </label>
      <div className="flex flex-col gap-1 text-sm text-ink-muted">
        Your rating (optional)
        <RatingInput value={rating} onChange={setRating} />
      </div>
      <p className="text-xs text-ink-faint">
        Leave the date empty if you don&apos;t remember. Books you read before adding them don&apos;t add to your time read or
        streak.
      </p>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Button type="submit" disabled={pending}>
        {pending ? "Adding…" : "Add as read"}
      </Button>
    </form>
  );
}
