"use client";

import type { ComponentProps } from "react";
import { useFormStatus } from "react-dom";

/**
 * A submit button that shows it's working while its form's server action runs, so a tap
 * never looks ignored. Only the button that was pressed spins; the rest just wait.
 */
export function PendingButton({ children, disabled, ...props }: ComponentProps<"button">) {
  const { pending, data } = useFormStatus();
  // `data` is the submitted FormData; when the button has a name, only that button spins.
  const mine = pending && (!props.name || data?.get(props.name) === String(props.value ?? ""));
  return (
    <button {...props} disabled={disabled || (pending && !mine)} aria-busy={mine || undefined}>
      {mine && (
        <span aria-hidden className="size-3.5 animate-spin rounded-full border-2 border-current border-r-transparent" />
      )}
      {children}
    </button>
  );
}
