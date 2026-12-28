"use client";

import { unstable_rethrow } from "next/navigation";
import { useRef, useState, useTransition, type SubmitEvent } from "react";
import { TEXT_NOT_SAVED } from "@/domain/unsaved-text";
import { UNSENT } from "@/components/ui/save-form";

/**
 * A form you write in, whose words stay when the save doesn't work. React empties a form once
 * its action is done, whether or not it saved, and a lost connection takes the whole page to
 * the error screen; here both come back as `state.error` with everything still typed in.
 * `onSaved` runs after a save that worked, with the form (to empty it, say).
 */
export function useKeptForm<S extends { error?: string }>(
  action: (before: S, data: FormData) => Promise<S>,
  initial: S,
  onSaved?: (result: S, data: FormData, form: HTMLFormElement | null) => void,
) {
  const ref = useRef<HTMLFormElement>(null);
  const [state, setState] = useState(initial);
  const [pending, start] = useTransition();

  function onSubmit(event: SubmitEvent<HTMLFormElement>) {
    // Not a form action: React would empty the form when it's done, saved or not.
    event.preventDefault();
    if (pending) return;
    const data = new FormData(event.currentTarget, event.nativeEvent.submitter);
    start(async () => {
      let result: S;
      try {
        result = await action(state, data);
      } catch (error) {
        unstable_rethrow(error);
        result = { ...initial, error: UNSENT };
      }
      setState(result);
      // Tells the page's guard (unsaved-text-guard.tsx) that what was typed is still only here.
      if (result.error) ref.current?.dispatchEvent(new Event(TEXT_NOT_SAVED, { bubbles: true }));
      else onSaved?.(result, data, ref.current);
    });
  }
  return { state, pending, form: { ref, onSubmit } };
}
