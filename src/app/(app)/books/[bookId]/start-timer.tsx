"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { Button } from "@/components/ui/button";
import { TIMER_WORDS } from "@/domain/reading-timer";
import { startTimerAction } from "../timer-actions";

/**
 * "Start timer" beside Log progress: times a sitting with this book, however it's being read.
 * The timer then shows at the top of every page (and on the iPhone's Lock Screen).
 */
export function StartTimerButton({ shelfId, replacing }: { shelfId: string; replacing: boolean }) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  return (
    <>
      <Button
        variant="secondary"
        disabled={pending}
        // Another book's timer is running: starting this one ends it, so say so.
        aria-describedby={replacing ? `timer-note-${shelfId}` : undefined}
        onClick={() => {
          setError(null);
          startTransition(async () => {
            const result = await startTimerAction(shelfId);
            if (result.error) setError(result.error);
            else {
              router.refresh();
              window.scrollTo({ top: 0, behavior: "smooth" });
            }
          });
        }}
      >
        {pending ? "Starting…" : TIMER_WORDS.start}
      </Button>
      {replacing && (
        <span id={`timer-note-${shelfId}`} className="text-xs text-ink-faint">
          Stops the timer on your other book.
        </span>
      )}
      {error && (
        <span role="alert" className="text-sm text-danger">
          {error}
        </span>
      )}
    </>
  );
}
