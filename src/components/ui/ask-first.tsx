"use client";

import { useActionState, useEffect, useRef, useState, type ReactNode } from "react";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";

/**
 * "Unfriend Maya?" with the button that does it and a way out: one more tap before something
 * that's hard to take back. Takes the keyboard's focus as it opens, so a screen reader reads the
 * question. The caller shows it in place of (or under) the button that asked. An action that
 * couldn't do it returns `{ error }`, and the question stays up with the reason.
 */
export function AskFirst({
  question,
  detail,
  confirmLabel,
  danger = false,
  action,
  fields,
  onCancel,
  cancelLabel = "Cancel",
  big = false,
  children,
}: {
  question: string;
  detail?: string;
  confirmLabel: string;
  danger?: boolean;
  action: (formData: FormData) => void | Promise<void | { error?: string }>;
  /** The hidden inputs the action reads. */
  fields: Record<string, string>;
  onCancel: () => void;
  cancelLabel?: string;
  /** For a page's one big step: the question is a heading and the buttons are full size. */
  big?: boolean;
  /** Something to choose before saying yes, over the buttons. Its inputs go to the action too. */
  children?: ReactNode;
}) {
  const size = big ? "md" : "sm";
  const box = useRef<HTMLDivElement>(null);
  const [problem, submit] = useActionState(async (_before: string | null, form: FormData) => {
    const result = await action(form);
    return (result && result.error) || null;
  }, null);
  // All of it in view, clear of the header and (on a phone) the tab bar: it often opens at the
  // foot of a list, where the buttons would otherwise sit under the bar.
  useEffect(() => {
    box.current?.focus({ preventScroll: true });
    box.current?.scrollIntoView({ block: "nearest" });
  }, []);
  return (
    <div
      ref={box}
      tabIndex={-1}
      role="alertdialog"
      aria-label={question}
      onKeyDown={(e) => e.key === "Escape" && onCancel()}
      className="flex basis-full animate-settle-in scroll-mt-24 scroll-mb-28 flex-col gap-3 rounded-xl border border-line bg-surface-sunken p-4 sm:scroll-mb-6"
    >
      {big ? (
        <>
          <p className="font-display text-xl font-semibold tracking-tight text-ink">{question}</p>
          {detail && <p className="text-sm text-ink-muted">{detail}</p>}
        </>
      ) : (
        <p className="text-sm text-ink-muted">
          <span className="font-medium text-ink">{question}</span>
          {detail && ` ${detail}`}
        </p>
      )}
      <form action={submit} className="flex flex-wrap items-center gap-2">
        {children && <div className="flex basis-full flex-col gap-3 pb-1">{children}</div>}
        {Object.entries(fields).map(([name, value]) => (
          <input key={name} type="hidden" name={name} value={value} />
        ))}
        <Button type="submit" size={size} variant={danger ? "danger" : "primary"}>
          {confirmLabel}
        </Button>
        <Button size={size} variant="ghost" onClick={onCancel}>
          {cancelLabel}
        </Button>
      </form>
      {problem && <ErrorText>{problem}</ErrorText>}
    </div>
  );
}

/**
 * A button that asks first: tapped, the question takes its place, with the button that does it
 * and Cancel. For removing or deleting something from a page that otherwise has no state of its
 * own. Put it in a row that wraps: the question takes a line to itself.
 */
export function AskFirstButton({
  label,
  ariaLabel,
  variant = "ghost",
  edge,
  ...ask
}: Omit<Parameters<typeof AskFirst>[0], "onCancel"> & {
  label: string;
  /** Starts with `label`, then says what it's for ("Remove Dune from Up next"). */
  ariaLabel?: string;
  variant?: "ghost" | "secondary" | "primary";
  /** For the ghost look at the edge of a row: see `Edge` in button.tsx. */
  edge?: "start" | "end";
}) {
  const [asking, setAsking] = useState(false);
  if (asking) return <AskFirst {...ask} onCancel={() => setAsking(false)} />;
  return (
    <Button size="sm" variant={variant} edge={edge} aria-label={ariaLabel} onClick={() => setAsking(true)}>
      {label}
    </Button>
  );
}
