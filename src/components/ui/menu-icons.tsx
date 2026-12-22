import { cn } from "@/lib/cn";

/** The knob of a row that is a switch (the row itself is the button). */
export function SwitchKnob({ on }: { on: boolean }) {
  return (
    <span
      aria-hidden
      className={cn(
        "relative h-6 w-10 shrink-0 rounded-full transition-colors",
        on ? "bg-primary" : "bg-surface-sunken ring-1 ring-inset ring-line-strong",
      )}
    >
      <span
        className={cn(
          "absolute top-0.5 size-5 rounded-full transition-[left]",
          on ? "left-[18px] bg-primary-ink" : "left-0.5 bg-ink-muted",
        )}
      />
    </span>
  );
}

export function Check() {
  return (
    <svg
      aria-hidden
      viewBox="0 0 20 20"
      className="size-4 shrink-0 text-accent"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.2"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="M4.5 10.5 8.5 14.5 15.5 6" />
    </svg>
  );
}

export function Chevron() {
  return (
    <svg
      aria-hidden
      viewBox="0 0 20 20"
      className="size-3.5 shrink-0 text-ink-faint"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="M5 7.5 10 12.5 15 7.5" />
    </svg>
  );
}

/** A row that leads somewhere else. */
export function Forward() {
  return (
    <svg
      aria-hidden
      viewBox="0 0 20 20"
      className="size-4 shrink-0 text-ink-faint"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="m8 5 5 5-5 5" />
    </svg>
  );
}
