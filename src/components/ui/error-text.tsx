import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

/**
 * Why the thing just pressed didn't work, in a line beside it; read out as it appears. Alert is
 * the boxed one for the top of a form, and a Field shows its own.
 */
export function ErrorText({ id, children, className }: { id?: string; children: ReactNode; className?: string }) {
  return (
    <p id={id} role="alert" className={cn("text-sm text-danger", className)}>
      {children}
    </p>
  );
}
