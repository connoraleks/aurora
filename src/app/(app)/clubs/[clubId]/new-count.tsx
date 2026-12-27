import { cn } from "@/lib/cn";

/**
 * "3 new" on a Discussion button: unread comments and replies in that book's discussion.
 * `onButton`: on a filled button, which on a club's page can be the accent itself.
 */
export function NewCount({ n, onButton = false }: { n: number; onButton?: boolean }) {
  return (
    // Read out as part of the button: "Discussion 2 new".
    <span className={cn("ml-1.5 rounded-full px-1.5 py-px text-[11px] font-semibold leading-4 tabular-nums", onButton ? "bg-primary-ink text-primary" : "bg-accent text-accent-ink")}>
      {n > 99 ? "99+" : n} new
    </span>
  );
}
