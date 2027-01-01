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

/** The ✕ that closes, clears or takes something off. Its button says what it does. */
export function Cross({ className = "size-4", strokeWidth = 2 }: { className?: string; strokeWidth?: number }) {
  return (
    <svg aria-hidden viewBox="0 0 16 16" className={className} fill="none" stroke="currentColor" strokeWidth={strokeWidth} strokeLinecap="round">
      <path d="M4 4l8 8M12 4l-8 8" />
    </svg>
  );
}

/** A row that leads somewhere else. */
export function Forward({ className }: { className?: string }) {
  return (
    <svg
      aria-hidden
      viewBox="0 0 20 20"
      className={cn("size-4 shrink-0 text-ink-faint", className)}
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

/** Up and down arrows: this button shows one choice from a list. Headings that fold use Chevron. */
export function PickOne() {
  return (
    <svg
      aria-hidden
      viewBox="0 0 14 20"
      className="h-4 w-3 shrink-0 text-ink-muted"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="M3 7.5 7 3.5l4 4M3 12.5l4 4 4-4" />
    </svg>
  );
}

/** Books standing on a shelf. */
export function Books() {
  return (
    <svg
      aria-hidden
      viewBox="0 0 20 20"
      className="size-4 shrink-0 text-ink-muted"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d="M3 3.5h3.6v13H3zM6.6 5.5h3.6v11H6.6zM11.7 5.6l2.9-.8 2.9 10.8-2.9.8z" />
    </svg>
  );
}

/** An arrow out of a tray: share. */
export function ShareIcon({ className = "size-5" }: { className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className={className} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M12 14.5V3.5M8 7l4-3.8L16 7M7.5 10.5H6.7A1.7 1.7 0 0 0 5 12.2v6.6a1.7 1.7 0 0 0 1.7 1.7h10.6a1.7 1.7 0 0 0 1.7-1.7v-6.6a1.7 1.7 0 0 0-1.7-1.7h-.8" />
    </svg>
  );
}

/** To change what it stands beside. */
export function PencilIcon({ className = "size-[18px]" }: { className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className={className} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M4 20l1-4L16.5 4.5a2.1 2.1 0 0 1 3 3L8 19l-4 1zM14.5 6.5l3 3" />
    </svg>
  );
}
